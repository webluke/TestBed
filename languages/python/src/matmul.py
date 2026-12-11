"""Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices.

Approach: lists of lists of floats. B is transposed first so the inner product is a sum over
two rows, computed with sum(map(operator.mul, ...)), which is the fastest pure-Python form
without numpy (numpy is not in the standard library).
"""
import sys
from operator import mul

MOD = 2147483647


def main() -> None:
    n = int(sys.argv[1])
    state = 42

    def fill():
        nonlocal state
        m = []
        for _ in range(n):
            row = []
            for _ in range(n):
                state = state * 48271 % MOD
                row.append(state / MOD)
            m.append(row)
        return m

    a = fill()
    b = fill()
    bt = [list(col) for col in zip(*b)]        # transpose: bt[j] is column j of B

    trace = 0.0
    total = 0.0
    for i, arow in enumerate(a):
        crow = [sum(map(mul, arow, bcol)) for bcol in bt]
        trace += crow[i]
        total += sum(crow)
    print(f"trace={trace:.6f}")
    print(f"sum={total:.6f}")


if __name__ == "__main__":
    main()
