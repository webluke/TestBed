' Task: primes - Sieve of Eratosthenes up to N; print the count, sum and largest prime.
'
' Approach: a Boolean() of N+1 flags (one byte each in .NET), all True except 0 and 1. For each
' i with i*i <= N that is still prime, every multiple from i*i upwards is cleared. A final pass
' collects count, sum (Long: about 1.2e13 at the default size) and the last prime.
'
' VB.NET notes: "Dim a(n) As T" declares upper bound n, i.e. n+1 elements, which is exactly what the
' sieve needs. Integer overflow checking is on (the VB default), so i * i is computed as Long.
Imports System.Globalization

Module Program
    Sub Main(args As String())
        Dim n = Integer.Parse(args(0), CultureInfo.InvariantCulture)

        Dim isPrime(n) As Boolean
        For i = 2 To n
            isPrime(i) = True
        Next

        Dim p = 2
        Do While CLng(p) * p <= n
            If isPrime(p) Then
                For multiple = p * p To n Step p
                    isPrime(multiple) = False
                Next
            End If
            p += 1
        Loop

        Dim count As Long = 0, sum As Long = 0, last As Long = 0
        For i = 2 To n
            If isPrime(i) Then
                count += 1
                sum += i
                last = i
            End If
        Next

        Console.WriteLine($"count={count}")
        Console.WriteLine($"sum={sum}")
        Console.WriteLine($"last={last}")
    End Sub
End Module
