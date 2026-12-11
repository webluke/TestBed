' Task: matmul - naive O(n^3) multiply of two LCG-filled n x n matrices; print trace and sum.
'
' Approach: matrices are flat row-major Double() arrays (one allocation each). The loop order is
' i-k-j: for each A(i,k), add A(i,k) * (row k of B) into row i of C, so the innermost loop walks
' B and C sequentially. Plain scalar loops, no libraries.
'
' VB.NET notes: VB has true 2-D arrays (Double(,)), but flat arrays with precomputed row offsets are
' faster on .NET and just as readable here. Doubles are formatted with "F6" and the invariant culture.
Imports System.Globalization

Module Program
    ''' <summary>Park-Miller "minimal standard" LCG shared by all languages (see tasks/README.md).</summary>
    Private NotInheritable Class Lcg
        Private _state As Long

        Public Sub New(seed As Long)
            _state = seed
        End Sub

        Public Function NextValue() As Long
            _state = _state * 48271 Mod 2147483647
            Return _state
        End Function
    End Class

    Private Function Fill(n As Integer, rng As Lcg) As Double()
        Dim m(n * n - 1) As Double
        For i = 0 To m.Length - 1
            m(i) = rng.NextValue() / 2147483647.0
        Next
        Return m
    End Function

    Sub Main(args As String())
        Dim n = Integer.Parse(args(0), CultureInfo.InvariantCulture)
        Dim rng As New Lcg(42)
        Dim a = Fill(n, rng)
        Dim b = Fill(n, rng)                  ' same generator, continues after A
        Dim c(n * n - 1) As Double

        For i = 0 To n - 1
            Dim cRow = i * n
            For k = 0 To n - 1
                Dim aik = a(cRow + k)
                Dim bRow = k * n
                For j = 0 To n - 1
                    c(cRow + j) += aik * b(bRow + j)
                Next
            Next
        Next

        Dim trace = 0.0, sum = 0.0
        For i = 0 To n - 1
            trace += c(i * n + i)
        Next
        For Each v In c
            sum += v
        Next

        Console.WriteLine("trace=" & trace.ToString("F6", CultureInfo.InvariantCulture))
        Console.WriteLine("sum=" & sum.ToString("F6", CultureInfo.InvariantCulture))
    End Sub
End Module
