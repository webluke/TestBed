"""Task: primes - Sieve of Eratosthenes up to N.

Approach: a bytearray of N+1 flags. Multiples are cleared with extended-slice assignment
(sieve[i*i::i] = ...), which is the idiomatic Python way and runs the inner loop in C.
itertools.compress then yields the indexes still flagged as prime.
"""
import sys
from itertools import compress


def main() -> None:
    n = int(sys.argv[1])
    sieve = bytearray([1]) * (n + 1)
    sieve[0:2] = b"\x00\x00"
    i = 2
    while i * i <= n:
        if sieve[i]:
            # number of multiples from i*i to n inclusive
            sieve[i * i :: i] = bytes(len(range(i * i, n + 1, i)))
        i += 1

    count = total = last = 0
    for p in compress(range(n + 1), sieve):
        count += 1
        total += p
        last = p
    print(f"count={count}")
    print(f"sum={total}")
    print(f"last={last}")


if __name__ == "__main__":
    main()
