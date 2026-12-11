// Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices of doubles.
//
// Approach: a tiny Matrix type wrapping one flat std::vector<double> (row-major, contiguous,
// cache-friendly - a vector<vector<double>> would scatter the rows across the heap). The loop
// order is i-k-j so the innermost loop walks a row of B and a row of C with stride 1, which the
// compiler can vectorise without changing the arithmetic. The LCG is a small struct whose
// product state * 48271 (< 2^47) is exact in std::uint64_t.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

struct Lcg {
    std::uint64_t state;
    std::uint64_t next() { return state = state * 48271 % 2147483647; }
};

struct Matrix {
    std::size_t n;
    std::vector<double> cells;

    explicit Matrix(std::size_t size) : n(size), cells(size * size, 0.0) {}
    double& operator()(std::size_t i, std::size_t j) { return cells[i * n + j]; }
    double operator()(std::size_t i, std::size_t j) const { return cells[i * n + j]; }
};

static Matrix random_matrix(std::size_t n, Lcg& rng)
{
    Matrix m(n);
    for (double& x : m.cells) x = static_cast<double>(rng.next()) / 2147483647.0;
    return m;
}

int main(int argc, char** argv)
{
    if (argc < 2) {
        std::fputs("usage: matmul n\n", stderr);
        return 1;
    }
    const std::size_t n = std::strtoull(argv[1], nullptr, 10);

    Lcg rng{42};
    const Matrix a = random_matrix(n, rng);
    const Matrix b = random_matrix(n, rng);   // same generator, continues after A
    Matrix c(n);

    for (std::size_t i = 0; i < n; ++i)
        for (std::size_t k = 0; k < n; ++k) {
            const double aik = a(i, k);
            for (std::size_t j = 0; j < n; ++j) c(i, j) += aik * b(k, j);
        }

    double trace = 0.0, sum = 0.0;
    for (std::size_t i = 0; i < n; ++i) {
        trace += c(i, i);
        for (std::size_t j = 0; j < n; ++j) sum += c(i, j);
    }

    // printf gives "%.6f" directly; std::format would too, but its floating-point support is
    // still missing from some shipped standard libraries (older Apple libc++).
    std::printf("trace=%.6f\nsum=%.6f\n", trace, sum);
}
