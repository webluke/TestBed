// Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
//
// Approach: the sheet is read whole into an NSData; all parsing and evaluation is plain C over its
// bytes, as idiomatic Objective-C does for a compute kernel (Foundation has no expression parser,
// and NSExpression's grammar and error rules differ from the spec's). Each formula is tokenised by
// hand and parsed by recursive descent (one function per grammar rule) into a tree of C nodes;
// refs are resolved to cell indices while parsing (all cells are read first, a small open-
// addressing hash table maps (column, row) to the index). Cycles are decided statically: every
// formula's dependencies (refs and range cells, in all IF branches) are collected, and Kahn's
// algorithm orders the formula cells with an explicit queue, so the 10,000-cell chain needs no
// deep recursion. Cells the queue never reaches are on, or downstream of, a cycle: #CYCLE.
// Evaluating one formula is recursive over its own (shallow) tree only.
//
// A value is a double plus an error code; every evaluation step returns the first error it meets
// (left to right), which is the spec's propagation rule. Numbers are parsed with strtod (correctly
// rounded) and printed with printf's %.10g, with "0" for both zeros.

#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { OK = 0, E_CYCLE, E_DIV0, E_NUM };
static const char *errorNames[] = { "", "#CYCLE", "#DIV/0", "#NUM" };

enum Op { ADD, SUB, MUL, DIV, POW, LT, GT, LE, GE, EQ, NE };
enum Fn { F_SUM, F_AVG, F_MIN, F_MAX, F_IF, F_ROUND, F_ABS };
static const char *fnNames[] = { "SUM", "AVG", "MIN", "MAX", "IF", "ROUND", "ABS" };

enum NodeKind { N_NUM, N_REF, N_RANGE, N_NEG, N_BIN, N_CALL };
typedef struct Node Node;
struct Node {
    enum NodeKind kind;
    int op;                         // Op (N_BIN) or Fn (N_CALL)
    double num;                     // N_NUM
    int ref;                        // N_REF: the cell's index, or -1 if it is not in the file (value 0)
    int *cells, ncells;             // N_RANGE: the indices of the range's defined cells, row-major
    Node *a, *b;                    // N_NEG (a), N_BIN (a, b)
    Node **args;                    // N_CALL
    int nargs;
};

enum TokKind { T_NUM, T_REF, T_NAME, T_OP, T_LPAREN, T_RPAREN, T_COMMA, T_COLON, T_END };
typedef struct { enum TokKind kind; double num; int col, row, op; } Token;

// ---------------------------------------------------------------- cells

static int n;                       // number of cells
static int *cols, *rows;            // per cell
static char **refs;                 // per cell, NUL-terminated
static int *table;                  // hash table of cell indices (-1 = empty)
static int tableSize;

static unsigned hashKey(int col, int row) { return (unsigned)col * 2654435761u ^ (unsigned)row * 40503u; }

static int lookup(int col, int row)
{
    for (unsigned h = hashKey(col, row) & (unsigned)(tableSize - 1); table[h] >= 0; h = (h + 1) & (unsigned)(tableSize - 1)) {
        if (cols[table[h]] == col && rows[table[h]] == row) return table[h];
    }
    return -1;
}

static void insert(int i)
{
    unsigned h = hashKey(cols[i], rows[i]) & (unsigned)(tableSize - 1);
    while (table[h] >= 0) h = (h + 1) & (unsigned)(tableSize - 1);
    table[h] = i;
}

static int isUpper(char c) { return c >= 'A' && c <= 'Z'; }
static int isDigit(char c) { return c >= '0' && c <= '9'; }

/// Splits a ref like "AB12" (exactly `len` bytes) into column and row; 0 if it is not one.
static int parseRef(const char *s, int len, int *col, int *row)
{
    int i = 0, c = 0, r = 0;
    while (i < len && isUpper(s[i])) c = c * 26 + (s[i++] - 'A' + 1);
    if (i == 0 || i == len) return 0;
    for (; i < len; i++) {
        if (!isDigit(s[i])) return 0;
        r = r * 10 + (s[i] - '0');
    }
    *col = c;
    *row = r;
    return 1;
}

// ---------------------------------------------------------------- parser

static void parseError(const char *ref, const char *message)
{
    fprintf(stderr, "%s: %s\n", ref, message);
    exit(1);
}

typedef struct {
    Token *toks;
    int count, i;
    const char *ref;                // for error messages
} Parser;

static Node *newNode(enum NodeKind kind)
{
    Node *node = calloc(1, sizeof *node);
    node->kind = kind;
    return node;
}

static int tokenize(const char *s, const char *end, Token *out, int max)
{
    int k = 0;
    while (s < end) {
        if (k >= max - 1) return -1;
        const char *start = s;
        char c = *s;
        if (c == ' ') {
            s++;
            continue;
        }
        if (isDigit(c)) {
            while (s < end && isDigit(*s)) s++;
            if (s + 1 < end && *s == '.' && isDigit(s[1])) {
                s++;
                while (s < end && isDigit(*s)) s++;
            }
            char buf[64];
            int len = (int)(s - start) < 63 ? (int)(s - start) : 63;
            memcpy(buf, start, (size_t)len);
            buf[len] = '\0';
            out[k++] = (Token){ T_NUM, strtod(buf, NULL), 0, 0, 0 };
        } else if (isUpper(c)) {
            while (s < end && isUpper(*s)) s++;
            if (s < end && isDigit(*s)) {
                while (s < end && isDigit(*s)) s++;
                Token t = { T_REF, 0, 0, 0, 0 };
                parseRef(start, (int)(s - start), &t.col, &t.row);
                out[k++] = t;
            } else {
                int f = -1;
                for (int j = 0; j < 7; j++) {
                    if ((size_t)(s - start) == strlen(fnNames[j]) && memcmp(start, fnNames[j], (size_t)(s - start)) == 0) f = j;
                }
                if (f < 0) return -2;
                out[k++] = (Token){ T_NAME, 0, 0, 0, f };
            }
        } else {
            char next = s + 1 < end ? s[1] : 0;
            int len = 1;
            Token t = { T_OP, 0, 0, 0, 0 };
            if (c == '<' && next == '=') { t.op = LE; len = 2; }
            else if (c == '>' && next == '=') { t.op = GE; len = 2; }
            else if (c == '<' && next == '>') { t.op = NE; len = 2; }
            else if (c == '<') t.op = LT;
            else if (c == '>') t.op = GT;
            else if (c == '=') t.op = EQ;
            else if (c == '+') t.op = ADD;
            else if (c == '-') t.op = SUB;
            else if (c == '*') t.op = MUL;
            else if (c == '/') t.op = DIV;
            else if (c == '^') t.op = POW;
            else if (c == '(') t.kind = T_LPAREN;
            else if (c == ')') t.kind = T_RPAREN;
            else if (c == ',') t.kind = T_COMMA;
            else if (c == ':') t.kind = T_COLON;
            else return -3;
            out[k++] = t;
            s += len;
        }
    }
    out[k] = (Token){ T_END, 0, 0, 0, 0 };
    return k;
}

static Token *peek(Parser *p, int k) { return &p->toks[p->i + k < p->count ? p->i + k : p->count]; }

static int take(Parser *p, enum TokKind kind)
{
    if (peek(p, 0)->kind != kind) return 0;
    p->i++;
    return 1;
}

static void expect(Parser *p, enum TokKind kind)
{
    if (!take(p, kind)) parseError(p->ref, "unexpected token");
}

/// The next token's operator if it is one of `ops` (consumed), else -1.
static int takeOp(Parser *p, const int *ops, int nops)
{
    Token *t = peek(p, 0);
    if (t->kind != T_OP) return -1;
    for (int j = 0; j < nops; j++) {
        if (t->op == ops[j]) {
            p->i++;
            return t->op;
        }
    }
    return -1;
}

static Node *binary(int op, Node *a, Node *b)
{
    Node *node = newNode(N_BIN);
    node->op = op;
    node->a = a;
    node->b = b;
    return node;
}

static Node *compare(Parser *p);

static Node *argument(Parser *p);

static Node *primary(Parser *p)
{
    Token t = *peek(p, 0);
    if (t.kind == T_END) parseError(p->ref, "unexpected end");
    p->i++;
    switch (t.kind) {
    case T_NUM: {
        Node *node = newNode(N_NUM);
        node->num = t.num;
        return node;
    }
    case T_REF: {
        Node *node = newNode(N_REF);
        node->ref = lookup(t.col, t.row);
        return node;
    }
    case T_NAME: {
        expect(p, T_LPAREN);
        Node *node = newNode(N_CALL);
        node->op = t.op;
        int cap = 4;
        node->args = malloc((size_t)cap * sizeof *node->args);
        node->args[node->nargs++] = argument(p);
        while (take(p, T_COMMA)) {
            if (node->nargs == cap) node->args = realloc(node->args, (size_t)(cap *= 2) * sizeof *node->args);
            node->args[node->nargs++] = argument(p);
        }
        expect(p, T_RPAREN);
        return node;
    }
    case T_LPAREN: {
        Node *node = compare(p);
        expect(p, T_RPAREN);
        return node;
    }
    default:
        parseError(p->ref, "unexpected token");
        return NULL;
    }
}

static Node *unary(Parser *p);

static Node *power(Parser *p)
{
    static const int ops[] = { POW };
    Node *base = primary(p);
    if (takeOp(p, ops, 1) >= 0) return binary(POW, base, unary(p));     // right-assoc, 2^-1
    return base;
}

static Node *unary(Parser *p)
{
    static const int ops[] = { SUB };
    if (takeOp(p, ops, 1) >= 0) {
        Node *node = newNode(N_NEG);
        node->a = unary(p);
        return node;
    }
    return power(p);
}

static Node *term(Parser *p)
{
    static const int ops[] = { MUL, DIV };
    Node *a = unary(p);
    int op;
    while ((op = takeOp(p, ops, 2)) >= 0) a = binary(op, a, unary(p));
    return a;
}

static Node *additive(Parser *p)
{
    static const int ops[] = { ADD, SUB };
    Node *a = term(p);
    int op;
    while ((op = takeOp(p, ops, 2)) >= 0) a = binary(op, a, term(p));
    return a;
}

static Node *compare(Parser *p)
{
    static const int ops[] = { LT, GT, LE, GE, EQ, NE };
    Node *a = additive(p);
    int op = takeOp(p, ops, 6);
    if (op >= 0) return binary(op, a, additive(p));
    return a;
}

/// `ref ":" ref | compare`; a range becomes the list of its defined cells, row-major.
static Node *argument(Parser *p)
{
    Token *t0 = peek(p, 0), *t1 = peek(p, 1), *t2 = peek(p, 2);
    if (t0->kind == T_REF && t1->kind == T_COLON && t2->kind == T_REF) {
        p->i += 3;
        int c1 = t0->col < t2->col ? t0->col : t2->col, c2 = t0->col < t2->col ? t2->col : t0->col;
        int r1 = t0->row < t2->row ? t0->row : t2->row, r2 = t0->row < t2->row ? t2->row : t0->row;
        Node *node = newNode(N_RANGE);
        long long area = (long long)(c2 - c1 + 1) * (r2 - r1 + 1);
        node->cells = malloc((size_t)(area < n ? area : n) * sizeof(int) + sizeof(int));
        for (int r = r1; r <= r2; r++) {
            for (int c = c1; c <= c2; c++) {
                int j = lookup(c, r);
                if (j >= 0) node->cells[node->ncells++] = j;
            }
        }
        return node;
    }
    return compare(p);
}

/// Adds the cells a formula mentions (refs and ranges, in every branch) to the list.
static void collect(const Node *node, int **list, int *count, int *cap)
{
    switch (node->kind) {
    case N_NUM: return;
    case N_REF:
        if (node->ref < 0) return;
        if (*count == *cap) *list = realloc(*list, (size_t)(*cap = *cap * 2 + 4) * sizeof(int));
        (*list)[(*count)++] = node->ref;
        return;
    case N_RANGE:
        for (int j = 0; j < node->ncells; j++) {
            if (*count == *cap) *list = realloc(*list, (size_t)(*cap = *cap * 2 + 4) * sizeof(int));
            (*list)[(*count)++] = node->cells[j];
        }
        return;
    case N_NEG: collect(node->a, list, count, cap); return;
    case N_BIN: collect(node->a, list, count, cap); collect(node->b, list, count, cap); return;
    case N_CALL: for (int j = 0; j < node->nargs; j++) collect(node->args[j], list, count, cap); return;
    }
}

// ---------------------------------------------------------------- evaluation

static double *values;              // per cell, valid once computed
static int *errs;                   // per cell: OK or an error code; -1 = not computed yet

static int checkFinite(double r, double *out)
{
    if (!isfinite(r)) return E_NUM;
    *out = r;
    return OK;
}

/// 10^k for k = 0..15, each an exact double.
static const double pow10s[16] = { 1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15 };

#define TRY(expr) do { int e_ = (expr); if (e_ != OK) return e_; } while (0)

static int eval(const Node *node, double *out);

static int cellValue(int j, double *out)
{
    if (errs[j] != OK) return errs[j];
    *out = values[j];
    return OK;
}

static int call(const Node *node, double *out)
{
    double x, k, c;
    switch (node->op) {
    case F_IF:
        TRY(eval(node->args[0], &c));
        return eval(node->args[c != 0 ? 1 : 2], out);
    case F_ABS:
        TRY(eval(node->args[0], &x));
        *out = fabs(x);
        return OK;
    case F_ROUND: {
        TRY(eval(node->args[0], &x));
        TRY(eval(node->args[1], &k));
        k = trunc(k);
        if (fabs(k) > 15) return E_NUM;
        double m = pow10s[(int)fabs(k)], r;
        if (k >= 0) {
            TRY(checkFinite(floor(fabs(x) * m + 0.5), &r));
            r /= m;
        } else {
            TRY(checkFinite(floor(fabs(x) / m + 0.5), &r));
            r *= m;
        }
        *out = x < 0 ? -r : r;
        return OK;
    }
    default: {
        // The values argument by argument, left to right; the first error is the result.
        double sum = 0, lo = 0, hi = 0, v;
        long long count = 0;
        for (int a = 0; a < node->nargs; a++) {
            const Node *arg = node->args[a];
            int many = arg->kind == N_RANGE ? arg->ncells : 1;
            for (int j = 0; j < many; j++) {
                TRY(arg->kind == N_RANGE ? cellValue(arg->cells[j], &v) : eval(arg, &v));
                sum += v;
                if (count == 0 || v < lo) lo = v;
                if (count == 0 || v > hi) hi = v;
                count++;
            }
        }
        switch (node->op) {
        case F_SUM: return checkFinite(sum, out);
        case F_AVG:
            if (count == 0) return E_DIV0;
            return checkFinite(sum / (double)count, out);
        case F_MIN: *out = lo; return OK;
        default: *out = hi; return OK;
        }
    }
    }
}

static int eval(const Node *node, double *out)
{
    double a, b;
    switch (node->kind) {
    case N_NUM: *out = node->num; return OK;
    case N_REF:
        if (node->ref < 0) { *out = 0; return OK; }
        return cellValue(node->ref, out);
    case N_RANGE: fprintf(stderr, "a range only appears as a function argument\n"); exit(1);
    case N_NEG:
        TRY(eval(node->a, &a));
        *out = -a;
        return OK;
    case N_CALL: return call(node, out);
    case N_BIN:
        TRY(eval(node->a, &a));
        TRY(eval(node->b, &b));
        switch (node->op) {
        case ADD: return checkFinite(a + b, out);
        case SUB: return checkFinite(a - b, out);
        case MUL: return checkFinite(a * b, out);
        case DIV:
            if (b == 0) return E_DIV0;
            return checkFinite(a / b, out);
        case POW: return checkFinite(pow(a, b), out);
        case LT: *out = a < b; return OK;
        case GT: *out = a > b; return OK;
        case LE: *out = a <= b; return OK;
        case GE: *out = a >= b; return OK;
        case EQ: *out = a == b; return OK;
        default: *out = a != b; return OK;
        }
    }
    return OK;
}

/// C's %.10g, with "0" for both zeros.
static void printNumber(double v)
{
    if (v == 0) printf("0"); else printf("%.10g", v);
}

static int intCompare(const void *a, const void *b) { int x = *(const int *)a, y = *(const int *)b; return x < y ? -1 : x > y; }

static int byColumnThenRow(const void *a, const void *b)
{
    int i = *(const int *)a, j = *(const int *)b;
    if (cols[i] != cols[j]) return cols[i] < cols[j] ? -1 : 1;
    return rows[i] < rows[j] ? -1 : rows[i] > rows[j];
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        NSData *data = argc >= 2 ? [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]] : nil;
        if (data == nil) {
            fprintf(stderr, "usage: spreadsheet sheet-path\n");
            return 1;
        }
        const char *bytes = [data bytes], *end = bytes + [data length];

        // Pass 1: refs, raw contents and the (column, row) -> index table.
        int lineCount = 0;
        for (const char *q = bytes; q < end; q++) lineCount += *q == '\n';
        lineCount++;
        cols = malloc((size_t)lineCount * sizeof *cols);
        rows = malloc((size_t)lineCount * sizeof *rows);
        refs = malloc((size_t)lineCount * sizeof *refs);
        const char **content = malloc((size_t)lineCount * sizeof *content), **contentEnd = malloc((size_t)lineCount * sizeof *contentEnd);
        for (const char *p = bytes; p < end;) {
            const char *nl = memchr(p, '\n', (size_t)(end - p)), *stop = nl ? nl : end;
            if (stop > p) {
                const char *eq = memchr(p, '=', (size_t)(stop - p));          // the first '=' ends the ref
                if (eq == NULL || !parseRef(p, (int)(eq - p), &cols[n], &rows[n])) {
                    fprintf(stderr, "bad line %d\n", n + 1);
                    return 1;
                }
                refs[n] = strndup(p, (size_t)(eq - p));
                content[n] = eq + 1;
                contentEnd[n] = stop;
                n++;
            }
            p = nl ? nl + 1 : end;
        }
        for (tableSize = 16; tableSize < 2 * n; tableSize *= 2) {}
        table = malloc((size_t)tableSize * sizeof *table);
        memset(table, -1, (size_t)tableSize * sizeof *table);
        for (int i = 0; i < n; i++) insert(i);

        // Pass 2: numbers, formula trees and dependencies.
        values = calloc((size_t)n, sizeof *values);
        errs = malloc((size_t)n * sizeof *errs);
        Node **ast = calloc((size_t)n, sizeof *ast);
        int **deps = calloc((size_t)n, sizeof *deps), *ndeps = calloc((size_t)n, sizeof *ndeps);
        int formulas = 0, maxTokens = 0;
        for (int i = 0; i < n; i++) {
            int len = (int)(contentEnd[i] - content[i]);
            if (len + 2 > maxTokens) maxTokens = len + 2;
        }
        Token *toks = malloc((size_t)maxTokens * sizeof *toks);
        for (int i = 0; i < n; i++) {
            errs[i] = -1;
            if (content[i] < contentEnd[i] && content[i][0] == '=') {
                formulas++;
                int count = tokenize(content[i] + 1, contentEnd[i], toks, maxTokens);
                if (count < 0) parseError(refs[i], "bad token");
                Parser p = { toks, count, 0, refs[i] };
                ast[i] = compare(&p);
                if (p.i != count) parseError(refs[i], "trailing tokens");
                int cap = 0;
                collect(ast[i], &deps[i], &ndeps[i], &cap);
                if (ndeps[i] > 1) {                                     // distinct cells only
                    qsort(deps[i], (size_t)ndeps[i], sizeof(int), intCompare);
                    int w = 1;
                    for (int j = 1; j < ndeps[i]; j++) if (deps[i][j] != deps[i][w - 1]) deps[i][w++] = deps[i][j];
                    ndeps[i] = w;
                }
            } else {
                char buf[64];
                int len = (int)(contentEnd[i] - content[i]) < 63 ? (int)(contentEnd[i] - content[i]) : 63;
                memcpy(buf, content[i], (size_t)len);
                buf[len] = '\0';
                values[i] = strtod(buf, NULL);
                errs[i] = OK;
            }
        }

        // Kahn's algorithm over the formula cells (number cells are ready from the start).
        int *waiting = calloc((size_t)n, sizeof *waiting), *nusers = calloc((size_t)n, sizeof *nusers);
        for (int i = 0; i < n; i++) {
            if (ast[i] == NULL) continue;
            for (int j = 0; j < ndeps[i]; j++) {
                if (ast[deps[i][j]] != NULL) { waiting[i]++; nusers[deps[i][j]]++; }
            }
        }
        int **users = malloc((size_t)n * sizeof *users), *filled = calloc((size_t)n, sizeof *filled);
        for (int i = 0; i < n; i++) users[i] = malloc((size_t)nusers[i] * sizeof(int) + sizeof(int));
        for (int i = 0; i < n; i++) {
            if (ast[i] == NULL) continue;
            for (int j = 0; j < ndeps[i]; j++) {
                int d = deps[i][j];
                if (ast[d] != NULL) users[d][filled[d]++] = i;
            }
        }
        int *queue = malloc((size_t)n * sizeof *queue + sizeof(int)), head = 0, tail = 0;
        for (int i = 0; i < n; i++) if (ast[i] != NULL && waiting[i] == 0) queue[tail++] = i;
        while (head < tail) {
            int i = queue[head++];
            errs[i] = eval(ast[i], &values[i]);
            for (int u = 0; u < nusers[i]; u++) {
                if (--waiting[users[i][u]] == 0) queue[tail++] = users[i][u];
            }
        }
        int cycles = 0, errors = 0;
        for (int i = 0; i < n; i++) {
            if (errs[i] < 0) { errs[i] = E_CYCLE; cycles++; }
            if (errs[i] != OK) errors++;
        }

        printf("cells=%d\nformulas=%d\nerrors=%d\ncycles=%d\n", n, formulas, errors, cycles);
        for (int i = 0; i < n; i += 97) {
            printf("cell %s ", refs[i]);
            if (errs[i] != OK) printf("%s", errorNames[errs[i]]); else printNumber(values[i]);
            printf("\n");
        }
        // Column sums: per column in column order, the cells in ascending row order.
        int *order = malloc((size_t)n * sizeof *order + sizeof(int));
        for (int i = 0; i < n; i++) order[i] = i;
        qsort(order, (size_t)n, sizeof *order, byColumnThenRow);
        for (int k = 0; k < n;) {
            int col = cols[order[k]], first = order[k], bad = 0;
            double sum = 0;
            for (; k < n && cols[order[k]] == col; k++) {
                if (errs[order[k]] == OK) sum += values[order[k]]; else bad++;
            }
            int letters = 0;
            while (isUpper(refs[first][letters])) letters++;
            printf("col %.*s ", letters, refs[first]);
            printNumber(sum);
            printf(" %d\n", bad);
        }
    }
    return 0;
}
