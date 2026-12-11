"""Task: sort - generate N LCG integers, sort them with list.sort() (Timsort), print statistics."""
import sys

MOD = 2147483647


def main() -> None:
    n = int(sys.argv[1])
    state = 12345
    values = []
    append = values.append            # local alias avoids an attribute lookup per iteration
    for _ in range(n):
        state = state * 48271 % MOD
        append(state)
    values.sort()

    checksum = sum((v % 1000) * (i % 1000) for i, v in enumerate(values))
    print(f"min={values[0]}")
    print(f"max={values[-1]}")
    print(f"median={values[n // 2]}")
    print(f"checksum={checksum}")


if __name__ == "__main__":
    main()
