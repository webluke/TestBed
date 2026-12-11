/*
 * Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
 *
 * The whole file is read into memory. Cells are indexed by (column, row) in an open-addressing
 * hash table (ISO C has no map). Each formula is tokenised and parsed by recursive descent (one C
 * function per grammar rule) into nodes in one growing node array; children are node indices.
 * While parsing, a ref is resolved to its cell index once (-1 = not in the file, value 0), and a
 * range is expanded once into the list of its defined cells in row-major order, stored in one
 * shared int array. Those cell lists double as the dependency lists.
 *
 * Evaluation order is Kahn's algorithm over the formula cells with an explicit FIFO queue, so the
 * 10,000-cell reference chain never recurses over cells; formula cells the queue never reaches are
 * on or behind a cycle and become #CYCLE. Recursion only happens inside one formula's expression
 * tree, which is shallow. A value is a double plus an error code; the first error found, left to
 * right, wins. Numbers are parsed with strtod (correctly rounded) and printed with printf's "%.10g",
 * which is exactly the format the spec spells out (only -0 needs a special case).
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void die(const char *msg)
{
    fprintf(stderr, "spreadsheet: %s\n", msg);
    exit(1);
}

static void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        die("out of memory");
    return p;
}

/* ------------------------------------------------------------------ values */

enum { OK = 0, E_CYCLE, E_DIV0, E_NUM };
static const char *const ERROR_NAMES[] = { "", "#CYCLE", "#DIV/0", "#NUM" };

typedef struct {
    double v;
    int err;                      /* OK or an error code */
} Value;

static Value num(double v) { return (Value){ v, OK }; }
static Value error(int e) { return (Value){ 0, e }; }
static Value finite_or_num(double v) { return isfinite(v) ? num(v) : error(E_NUM); }

/* ------------------------------------------------------------------ cells */

typedef struct {
    const char *ref;              /* "B12" (spans into the file buffer) */
    int ref_len, col_len;
    int64_t col, row;
    const char *content;          /* text after the first '=' */
    int content_len;
    int root;                     /* formula: root node; -1 for a number cell */
    Value value;
    int done;
} Cell;

static Cell *cells;
static size_t n_cells;

/* (col, row) -> cell index, open addressing on a 64-bit key. */
static int64_t *slot_keys;
static int32_t *slot_cells;
static size_t slot_mask;

static uint64_t key_of(int64_t col, int64_t row) { return (uint64_t)col << 40 | (uint64_t)row; }

static size_t slot_of(uint64_t key)
{
    uint64_t h = key * 0x9E3779B97F4A7C15ull;
    size_t i = (size_t)(h >> 20) & slot_mask;
    while (slot_cells[i] >= 0 && (uint64_t)slot_keys[i] != key)
        i = (i + 1) & slot_mask;
    return i;
}

/* The index of the cell at (col, row), or -1 if it is not in the file. */
static int32_t find_cell(int64_t col, int64_t row) { return slot_cells[slot_of(key_of(col, row))]; }

/* ------------------------------------------------------------------ expression nodes */

enum { N_NUM, N_REF, N_RANGE, N_NEG, N_BIN, N_FN };
enum { F_SUM, F_AVG, F_MIN, F_MAX, F_IF, F_ROUND, F_ABS };
static const char *const FN_NAMES[] = { "SUM", "AVG", "MIN", "MAX", "IF", "ROUND", "ABS" };

typedef struct {
    int kind;
    int op;                       /* N_BIN: '+', '-', '*', '/', '^', '<', '>', 'l' (<=), 'g' (>=), '=', 'n' (<>); N_FN: F_* */
    double num;                   /* N_NUM */
    int32_t cell;                 /* N_REF: cell index or -1 */
    int a, b;                     /* N_NEG/N_BIN children; N_FN: first argument; N_RANGE: offset into range_cells */
    int count;                    /* N_RANGE: number of cells; N_FN: number of arguments */
    int next;                     /* next argument of the same function, -1 at the end */
} Node;

static Node *nodes;
static size_t n_nodes, cap_nodes;
static int32_t *range_cells;
static size_t n_range_cells, cap_range_cells;

static int new_node(Node n)
{
    if (n_nodes == cap_nodes) {
        cap_nodes = cap_nodes ? cap_nodes * 2 : 1024;
        nodes = xrealloc(nodes, cap_nodes * sizeof(Node));
    }
    n.next = -1;
    nodes[n_nodes] = n;
    return (int)n_nodes++;
}

static void push_range_cell(int32_t c)
{
    if (n_range_cells == cap_range_cells) {
        cap_range_cells = cap_range_cells ? cap_range_cells * 2 : 4096;
        range_cells = xrealloc(range_cells, cap_range_cells * sizeof(int32_t));
    }
    range_cells[n_range_cells++] = c;
}

/* ------------------------------------------------------------------ tokenizer + parser */

enum { T_END, T_NUM, T_REF, T_FN, T_OP };

typedef struct {
    const char *p, *end;
    int type;                     /* current token */
    int op;                       /* T_OP: see Node.op, plus '(' ')' ',' ':' */
    double num;
    int64_t col, row;
    int fn;
} Parser;

static void syntax_error(void) { die("bad formula"); }

static int is_upper(char c) { return c >= 'A' && c <= 'Z'; }
static int is_digit(char c) { return c >= '0' && c <= '9'; }

/* Reads the next token into ps. */
static void next_token(Parser *ps)
{
    const char *p = ps->p, *end = ps->end;
    while (p < end && *p == ' ')
        p++;
    if (p == end) {
        ps->type = T_END;
        ps->p = p;
        return;
    }
    if (is_digit(*p)) {                                       /* [0-9]+ ( . [0-9]+ )? */
        char tmp[64];
        const char *s = p;
        while (p < end && is_digit(*p))
            p++;
        if (p + 1 < end && *p == '.' && is_digit(p[1])) {
            p++;
            while (p < end && is_digit(*p))
                p++;
        }
        if (p - s >= (long)sizeof tmp)
            syntax_error();
        memcpy(tmp, s, (size_t)(p - s));
        tmp[p - s] = '\0';
        ps->type = T_NUM;
        ps->num = strtod(tmp, NULL);
    } else if (is_upper(*p)) {                                /* ref or function name */
        const char *s = p;
        int64_t col = 0;
        while (p < end && is_upper(*p))
            col = col * 26 + (*p++ - 'A' + 1);
        if (p < end && is_digit(*p)) {
            int64_t row = 0;
            while (p < end && is_digit(*p))
                row = row * 10 + (*p++ - '0');
            ps->type = T_REF;
            ps->col = col;
            ps->row = row;
        } else {
            ps->type = T_FN;
            ps->fn = -1;
            for (int i = 0; i < 7; i++)
                if ((size_t)(p - s) == strlen(FN_NAMES[i]) && memcmp(s, FN_NAMES[i], (size_t)(p - s)) == 0)
                    ps->fn = i;
            if (ps->fn < 0)
                syntax_error();
        }
    } else {
        char c = *p++;
        ps->type = T_OP;
        ps->op = c;
        if (c == '<' && p < end && *p == '=') {
            ps->op = 'l';
            p++;
        } else if (c == '<' && p < end && *p == '>') {
            ps->op = 'n';
            p++;
        } else if (c == '>' && p < end && *p == '=') {
            ps->op = 'g';
            p++;
        } else if (!strchr("+-*/^(),:<>=", c)) {
            syntax_error();
        }
    }
    ps->p = p;
}

static int is_op(const Parser *ps, int op) { return ps->type == T_OP && ps->op == op; }

static void expect(Parser *ps, int op)
{
    if (!is_op(ps, op))
        syntax_error();
    next_token(ps);
}

static int parse_compare(Parser *ps);

static int bin(int op, int a, int b) { return new_node((Node){ .kind = N_BIN, .op = op, .a = a, .b = b }); }

/* arg = ref ":" ref | compare. A range becomes the list of its defined cells, row-major. */
static int parse_arg(Parser *ps)
{
    if (ps->type == T_REF) {
        Parser save = *ps;
        int64_t c1 = ps->col, r1 = ps->row;
        next_token(ps);
        if (is_op(ps, ':')) {
            next_token(ps);
            if (ps->type != T_REF)
                syntax_error();
            int64_t c2 = ps->col, r2 = ps->row;
            next_token(ps);
            if (c1 > c2) { int64_t t = c1; c1 = c2; c2 = t; }
            if (r1 > r2) { int64_t t = r1; r1 = r2; r2 = t; }
            int offset = (int)n_range_cells;
            for (int64_t r = r1; r <= r2; r++)
                for (int64_t c = c1; c <= c2; c++) {
                    int32_t j = find_cell(c, r);
                    if (j >= 0)
                        push_range_cell(j);
                }
            return new_node((Node){ .kind = N_RANGE, .a = offset, .count = (int)n_range_cells - offset });
        }
        *ps = save;                                           /* not a range: re-read the ref */
    }
    return parse_compare(ps);
}

/* primary = number | ref | function | "(" compare ")" */
static int parse_primary(Parser *ps)
{
    if (ps->type == T_NUM) {
        int n = new_node((Node){ .kind = N_NUM, .num = ps->num });
        next_token(ps);
        return n;
    }
    if (ps->type == T_REF) {
        int n = new_node((Node){ .kind = N_REF, .cell = find_cell(ps->col, ps->row) });
        next_token(ps);
        return n;
    }
    if (ps->type == T_FN) {
        int fn = ps->fn;
        next_token(ps);
        expect(ps, '(');
        int first = parse_arg(ps), last = first, count = 1;
        while (is_op(ps, ',')) {
            next_token(ps);
            int a = parse_arg(ps);
            nodes[last].next = a;
            last = a;
            count++;
        }
        expect(ps, ')');
        if ((fn == F_IF && count != 3) || (fn == F_ROUND && count != 2) || (fn == F_ABS && count != 1))
            syntax_error();
        return new_node((Node){ .kind = N_FN, .op = fn, .a = first, .count = count });
    }
    if (is_op(ps, '(')) {
        next_token(ps);
        int n = parse_compare(ps);
        expect(ps, ')');
        return n;
    }
    syntax_error();
    return -1;
}

static int parse_unary(Parser *ps);

/* power = primary [ "^" unary ]  (right-associative through unary) */
static int parse_power(Parser *ps)
{
    int base = parse_primary(ps);
    if (is_op(ps, '^')) {
        next_token(ps);
        return bin('^', base, parse_unary(ps));
    }
    return base;
}

/* unary = "-" unary | power */
static int parse_unary(Parser *ps)
{
    if (is_op(ps, '-')) {
        next_token(ps);
        return new_node((Node){ .kind = N_NEG, .a = parse_unary(ps) });
    }
    return parse_power(ps);
}

static int parse_term(Parser *ps)
{
    int a = parse_unary(ps);
    while (is_op(ps, '*') || is_op(ps, '/')) {
        int op = ps->op;
        next_token(ps);
        a = bin(op, a, parse_unary(ps));
    }
    return a;
}

static int parse_additive(Parser *ps)
{
    int a = parse_term(ps);
    while (is_op(ps, '+') || is_op(ps, '-')) {
        int op = ps->op;
        next_token(ps);
        a = bin(op, a, parse_term(ps));
    }
    return a;
}

static int parse_compare(Parser *ps)
{
    int a = parse_additive(ps);
    if (ps->type == T_OP && strchr("<>lg=n", ps->op)) {
        int op = ps->op;
        next_token(ps);
        return bin(op, a, parse_additive(ps));
    }
    return a;
}

static int parse_formula(const char *text, int len)
{
    Parser ps = { text, text + len, 0, 0, 0, 0, 0, 0 };
    next_token(&ps);
    int root = parse_compare(&ps);
    if (ps.type != T_END)
        syntax_error();
    return root;
}

/* Appends the cells node n mentions (refs and ranges, every branch) to deps. */
static void collect(int n, int32_t **deps, size_t *len, size_t *cap)
{
    const Node *x = &nodes[n];
    switch (x->kind) {
    case N_REF:
    case N_RANGE: {
        int count = x->kind == N_REF ? (x->cell >= 0) : x->count;
        for (int i = 0; i < count; i++) {
            if (*len == *cap) {
                *cap = *cap ? *cap * 2 : 64;
                *deps = xrealloc(*deps, *cap * sizeof(int32_t));
            }
            (*deps)[(*len)++] = x->kind == N_REF ? x->cell : range_cells[x->a + i];
        }
        break;
    }
    case N_NEG: collect(x->a, deps, len, cap); break;
    case N_BIN:
        collect(x->a, deps, len, cap);
        collect(x->b, deps, len, cap);
        break;
    case N_FN:
        for (int a = x->a; a >= 0; a = nodes[a].next)
            collect(a, deps, len, cap);
        break;
    }
}

/* ------------------------------------------------------------------ evaluation */

static Value eval(int n);

/* The values of SUM/AVG/MIN/MAX arguments, folded as they come: the first error stops it. */
static Value aggregate(const Node *fn)
{
    double sum = 0, lo = 0, hi = 0;
    size_t count = 0;
    for (int a = fn->a; a >= 0; a = nodes[a].next) {
        const Node *arg = &nodes[a];
        int n = arg->kind == N_RANGE ? arg->count : 1;
        for (int i = 0; i < n; i++) {
            Value v = arg->kind == N_RANGE ? cells[range_cells[arg->a + i]].value : eval(a);
            if (v.err)
                return v;
            sum += v.v;
            if (count == 0 || v.v < lo)
                lo = v.v;
            if (count == 0 || v.v > hi)
                hi = v.v;
            count++;
        }
    }
    switch (fn->op) {
    case F_SUM: return finite_or_num(sum);
    case F_AVG: return count ? finite_or_num(sum / (double)count) : error(E_DIV0);
    case F_MIN: return num(count ? lo : 0);
    default: return num(count ? hi : 0);
    }
}

/* ROUND(x, n): half away from zero, exactly the double operations of the spec. */
static Value round_fn(Value x, Value d)
{
    if (x.err)
        return x;
    if (d.err)
        return d;
    if (fabs(d.v) >= 16)                          /* |trunc(n)| > 15 */
        return error(E_NUM);
    int k = (int)d.v;                             /* truncates toward zero */
    double m = 1;
    for (int i = 0; i < abs(k); i++)
        m *= 10;
    double t = k >= 0 ? fabs(x.v) * m + 0.5 : fabs(x.v) / m + 0.5;
    if (!isfinite(t))
        return error(E_NUM);
    double r = k >= 0 ? floor(t) / m : floor(t) * m;
    return num(x.v < 0 ? -r : r);
}

static Value eval(int n)
{
    const Node *x = &nodes[n];
    switch (x->kind) {
    case N_NUM: return num(x->num);
    case N_REF: return x->cell >= 0 ? cells[x->cell].value : num(0);
    case N_NEG: {
        Value v = eval(x->a);
        return v.err ? v : num(-v.v);
    }
    case N_FN:
        if (x->op == F_IF) {
            int c = x->a, t = nodes[c].next, f = nodes[t].next;
            Value cond = eval(c);
            if (cond.err)
                return cond;
            return eval(cond.v != 0 ? t : f);       /* only the chosen branch */
        }
        if (x->op == F_ABS) {
            Value v = eval(x->a);
            return v.err ? v : num(fabs(v.v));
        }
        if (x->op == F_ROUND) {
            Value v = eval(x->a);
            if (v.err)
                return v;
            return round_fn(v, eval(nodes[x->a].next));
        }
        return aggregate(x);
    case N_BIN: {
        Value a = eval(x->a);
        if (a.err)
            return a;
        Value b = eval(x->b);
        if (b.err)
            return b;
        switch (x->op) {
        case '+': return finite_or_num(a.v + b.v);
        case '-': return finite_or_num(a.v - b.v);
        case '*': return finite_or_num(a.v * b.v);
        case '/': return b.v == 0 ? error(E_DIV0) : finite_or_num(a.v / b.v);
        case '^': return finite_or_num(pow(a.v, b.v));
        case '<': return num(a.v < b.v);
        case '>': return num(a.v > b.v);
        case 'l': return num(a.v <= b.v);
        case 'g': return num(a.v >= b.v);
        case '=': return num(a.v == b.v);
        default: return num(a.v != b.v);
        }
    }
    }
    die("bad node");
    return num(0);
}

/* ------------------------------------------------------------------ output */

/* %.10g, with 0 and -0 both printed as "0". */
static void print_number(const char *prefix, Value v, const char *suffix)
{
    if (v.err)
        printf("%s%s%s", prefix, ERROR_NAMES[v.err], suffix);
    else if (v.v == 0)
        printf("%s0%s", prefix, suffix);
    else
        printf("%s%.10g%s", prefix, v.v, suffix);
}

static int by_col_row(const void *a, const void *b)
{
    const Cell *x = &cells[*(const int32_t *)a], *y = &cells[*(const int32_t *)b];
    if (x->col != y->col)
        return x->col < y->col ? -1 : 1;
    return (x->row > y->row) - (x->row < y->row);
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: spreadsheet sheet.txt\n");
        return 2;
    }
    FILE *f = fopen(argv[1], "rb");
    if (!f)
        die("cannot open the sheet");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *text = xrealloc(NULL, (size_t)size + 1);
    if (fread(text, 1, (size_t)size, f) != (size_t)size)
        die("read error");
    fclose(f);
    text[size] = '\0';

    /* Pass 1: split the lines into cells and index them by (col, row). */
    size_t cap = 1;
    for (long i = 0; i < size; i++)
        cap += text[i] == '\n';
    cells = xrealloc(NULL, cap * sizeof(Cell));
    size_t slots = 16;
    while (slots < 2 * cap)
        slots *= 2;
    slot_mask = slots - 1;
    slot_keys = xrealloc(NULL, slots * sizeof(int64_t));
    slot_cells = xrealloc(NULL, slots * sizeof(int32_t));
    memset(slot_cells, 0xff, slots * sizeof(int32_t));        /* all -1 */
    for (const char *p = text, *end = text + size; p < end;) {
        const char *nl = memchr(p, '\n', (size_t)(end - p));
        if (!nl)
            nl = end;
        const char *eq = memchr(p, '=', (size_t)(nl - p));
        if (!eq)
            die("line without '='");
        Cell *c = &cells[n_cells];
        memset(c, 0, sizeof *c);
        c->ref = p;
        c->ref_len = (int)(eq - p);
        const char *q = p;
        while (q < eq && is_upper(*q))
            c->col = c->col * 26 + (*q++ - 'A' + 1);
        c->col_len = (int)(q - p);
        while (q < eq && is_digit(*q))
            c->row = c->row * 10 + (*q++ - '0');
        if (c->col_len == 0 || q == p + c->col_len || q != eq)
            die("bad cell reference");
        c->content = eq + 1;
        c->content_len = (int)(nl - eq - 1);
        size_t s = slot_of(key_of(c->col, c->row));
        slot_keys[s] = (int64_t)key_of(c->col, c->row);
        slot_cells[s] = (int32_t)n_cells++;
        p = nl + 1;
    }

    /* Pass 2: parse formulas (refs need the complete index), convert numbers. */
    size_t formulas = 0;
    for (size_t i = 0; i < n_cells; i++) {
        Cell *c = &cells[i];
        if (c->content_len > 0 && c->content[0] == '=') {
            formulas++;
            c->root = parse_formula(c->content + 1, c->content_len - 1);
        } else {
            char tmp[64];
            if (c->content_len >= (int)sizeof tmp)
                die("number too long");
            memcpy(tmp, c->content, (size_t)c->content_len);
            tmp[c->content_len] = '\0';
            c->root = -1;
            c->value = num(strtod(tmp, NULL));
            c->done = 1;
        }
    }

    /* Kahn's algorithm: waiting[i] = unfinished formula cells i depends on; users = reverse edges. */
    int32_t *waiting = calloc(n_cells, sizeof(int32_t));
    size_t *user_start = calloc(n_cells + 1, sizeof(size_t));
    int32_t *deps = NULL;
    size_t n_deps = 0, cap_deps = 0;
    size_t *dep_start = xrealloc(NULL, (n_cells + 1) * sizeof(size_t));
    if (!waiting || !user_start)
        die("out of memory");
    for (size_t i = 0; i < n_cells; i++) {
        dep_start[i] = n_deps;
        if (cells[i].root >= 0)
            collect(cells[i].root, &deps, &n_deps, &cap_deps);
    }
    dep_start[n_cells] = n_deps;
    for (size_t i = 0; i < n_cells; i++)                      /* count the edges per used cell */
        for (size_t d = dep_start[i]; d < dep_start[i + 1]; d++)
            if (cells[deps[d]].root >= 0) {
                waiting[i]++;
                user_start[deps[d] + 1]++;
            }
    for (size_t i = 0; i < n_cells; i++)
        user_start[i + 1] += user_start[i];
    int32_t *users = xrealloc(NULL, user_start[n_cells] * sizeof(int32_t));
    size_t *fill = xrealloc(NULL, (n_cells + 1) * sizeof(size_t));
    memcpy(fill, user_start, (n_cells + 1) * sizeof(size_t));
    for (size_t i = 0; i < n_cells; i++)
        for (size_t d = dep_start[i]; d < dep_start[i + 1]; d++)
            if (cells[deps[d]].root >= 0)
                users[fill[deps[d]]++] = (int32_t)i;

    int32_t *queue = xrealloc(NULL, n_cells * sizeof(int32_t));
    size_t head = 0, tail = 0;
    for (size_t i = 0; i < n_cells; i++)
        if (cells[i].root >= 0 && waiting[i] == 0)
            queue[tail++] = (int32_t)i;
    while (head < tail) {
        int32_t i = queue[head++];
        cells[i].value = eval(cells[i].root);
        cells[i].done = 1;
        for (size_t u = user_start[i]; u < user_start[i + 1]; u++)
            if (--waiting[users[u]] == 0)
                queue[tail++] = users[u];
    }
    size_t cycles = 0, errors = 0;
    for (size_t i = 0; i < n_cells; i++) {
        if (!cells[i].done) {
            cells[i].value = error(E_CYCLE);
            cycles++;
        }
        errors += cells[i].value.err != OK;
    }

    printf("cells=%zu\nformulas=%zu\nerrors=%zu\ncycles=%zu\n", n_cells, formulas, errors, cycles);
    for (size_t i = 0; i < n_cells; i += 97) {
        char prefix[64];
        snprintf(prefix, sizeof prefix, "cell %.*s ", cells[i].ref_len, cells[i].ref);
        print_number(prefix, cells[i].value, "\n");
    }

    /* Column sums: cells sorted by (column, row). */
    int32_t *order = xrealloc(NULL, n_cells * sizeof(int32_t));
    for (size_t i = 0; i < n_cells; i++)
        order[i] = (int32_t)i;
    qsort(order, n_cells, sizeof(int32_t), by_col_row);
    for (size_t i = 0; i < n_cells;) {
        const Cell *first = &cells[order[i]];
        double sum = 0;
        size_t errs = 0;
        for (; i < n_cells && cells[order[i]].col == first->col; i++) {
            const Cell *c = &cells[order[i]];
            if (c->value.err)
                errs++;
            else
                sum += c->value.v;
        }
        char prefix[64], suffix[32];
        snprintf(prefix, sizeof prefix, "col %.*s ", first->col_len, first->ref);
        snprintf(suffix, sizeof suffix, " %zu\n", errs);
        print_number(prefix, num(sum), suffix);
    }
    return 0;
}
