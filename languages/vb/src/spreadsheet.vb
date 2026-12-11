' Task: spreadsheet - parse and evaluate a sheet of numbers and formulas.
'
' Approach: two passes over the file: the first collects every cell's ref and content (so a
' formula can refer to cells defined later), the second parses each formula by recursive descent
' into a small expression tree. A range is resolved at parse time to the indices of its defined
' cells in row-major order, which is both its dependency list and what SUM/AVG/MIN/MAX iterate.
' Cells are evaluated in dependency order with Kahn's algorithm (an explicit Queue, no recursion
' over cells), so the 10,000-long chain in the input cannot overflow the stack; formula cells the
' queue never reaches are on, or downstream of, a cycle and become #CYCLE. Recursion depth is
' bounded by the nesting of one formula only.
'
' VB.NET notes: VB has no records or switch expressions, so the tree is a small class hierarchy
' (MustInherit Node) and each node evaluates itself (an overridden Eval). A value is a Structure
' (Double + error code). Numbers are formatted with "g10", which is C's %.10g in .NET Core 3.0+
' (correctly rounded, two-digit exponent, trailing zeros removed); only -0 needs a special case.
' Double.Parse is correctly rounded. VB's own "^" operator is Math.Pow, used here on purpose.
Imports System.Globalization
Imports System.IO
Imports System.Text

Public Enum ErrorCode As Byte
    None
    Cycle
    DivZero
    Num
End Enum

''' <summary>A cell or expression value: a Double, or an error.</summary>
Public Structure Value
    Public ReadOnly Number As Double, Err As ErrorCode

    Public Sub New(number As Double, err As ErrorCode)
        Me.Number = number
        Me.Err = err
    End Sub

    Public Shared Function [Of](d As Double) As Value
        Return New Value(d, ErrorCode.None)
    End Function

    Public Shared Function Fail(e As ErrorCode) As Value
        Return New Value(0, e)
    End Function

    ''' <summary>Not finite (infinity or NaN) becomes #NUM.</summary>
    Public Shared Function Finite(d As Double) As Value
        Return If(Double.IsFinite(d), [Of](d), Fail(ErrorCode.Num))
    End Function

    Public ReadOnly Property IsError As Boolean
        Get
            Return Err <> ErrorCode.None
        End Get
    End Property
End Structure

' Expression tree: each node evaluates itself against the cell values.
Public MustInherit Class Node
    Public MustOverride Function Eval(cells As Value()) As Value
End Class

Public NotInheritable Class Num
    Inherits Node
    Private ReadOnly number As Double

    Public Sub New(number As Double)
        Me.number = number
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Return Value.Of(number)
    End Function
End Class

Public NotInheritable Class Ref
    Inherits Node
    Private ReadOnly cell As Integer                 ' -1: not in the file (value 0)

    Public Sub New(cell As Integer)
        Me.cell = cell
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Return If(cell < 0, Value.Of(0), cells(cell))
    End Function
End Class

Public NotInheritable Class CellRange
    Inherits Node
    Public ReadOnly Cells As Integer()               ' defined cells, row-major

    Public Sub New(cells As Integer())
        Me.Cells = cells
    End Sub

    Public Overrides Function Eval(values As Value()) As Value
        Throw New InvalidOperationException("a range is only allowed as a function argument")
    End Function
End Class

Public NotInheritable Class Neg
    Inherits Node
    Private ReadOnly x As Node

    Public Sub New(x As Node)
        Me.x = x
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Dim v = x.Eval(cells)
        Return If(v.IsError, v, Value.Of(-v.Number))
    End Function
End Class

Public NotInheritable Class Binary
    Inherits Node
    Private ReadOnly op As Char, a As Node, b As Node   ' + - * / ^

    Public Sub New(op As Char, a As Node, b As Node)
        Me.op = op
        Me.a = a
        Me.b = b
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Dim x = a.Eval(cells)
        If x.IsError Then Return x
        Dim y = b.Eval(cells)
        If y.IsError Then Return y
        Select Case op
            Case "+"c : Return Value.Finite(x.Number + y.Number)
            Case "-"c : Return Value.Finite(x.Number - y.Number)
            Case "*"c : Return Value.Finite(x.Number * y.Number)
            Case "/"c : Return If(y.Number = 0, Value.Fail(ErrorCode.DivZero), Value.Finite(x.Number / y.Number))
            Case Else : Return Value.Finite(x.Number ^ y.Number)
        End Select
    End Function
End Class

Public NotInheritable Class Compare
    Inherits Node
    Private ReadOnly op As String, a As Node, b As Node  ' < > <= >= = <>

    Public Sub New(op As String, a As Node, b As Node)
        Me.op = op
        Me.a = a
        Me.b = b
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Dim x = a.Eval(cells)
        If x.IsError Then Return x
        Dim y = b.Eval(cells)
        If y.IsError Then Return y
        Dim result As Boolean
        Select Case op
            Case "<" : result = x.Number < y.Number
            Case ">" : result = x.Number > y.Number
            Case "<=" : result = x.Number <= y.Number
            Case ">=" : result = x.Number >= y.Number
            Case "=" : result = x.Number = y.Number
            Case Else : result = x.Number <> y.Number
        End Select
        Return Value.Of(If(result, 1, 0))
    End Function
End Class

Public NotInheritable Class [Call]
    Inherits Node
    Private ReadOnly name As String, args As Node()
    ''' <summary>10^0 .. 10^15 as exact doubles (for ROUND).</summary>
    Private Shared ReadOnly Pow10 As Double() = {1.0E0, 1.0E1, 1.0E2, 1.0E3, 1.0E4, 1.0E5, 1.0E6, 1.0E7, 1.0E8, 1.0E9,
                                                  1.0E10, 1.0E11, 1.0E12, 1.0E13, 1.0E14, 1.0E15}

    Public Sub New(name As String, args As Node())
        Me.name = name
        Me.args = args
    End Sub

    Public Overrides Function Eval(cells As Value()) As Value
        Dim v = EvalCall(cells)
        Return If(v.IsError, v, Value.Finite(v.Number))
    End Function

    Private Function EvalCall(cells As Value()) As Value
        Select Case name
            Case "IF"
                Dim c = args(0).Eval(cells)
                If c.IsError Then Return c
                Return If(c.Number <> 0, args(1), args(2)).Eval(cells)   ' only the chosen branch
            Case "ABS"
                Dim x = args(0).Eval(cells)
                Return If(x.IsError, x, Value.Of(Math.Abs(x.Number)))
            Case "ROUND"
                Dim x = args(0).Eval(cells)
                If x.IsError Then Return x
                Dim digits = args(1).Eval(cells)
                If digits.IsError Then Return digits
                Dim kd = Math.Truncate(digits.Number)
                If Math.Abs(kd) > 15 Then Return Value.Fail(ErrorCode.Num)
                Dim k = CInt(kd)
                Dim m = Pow10(Math.Abs(k)), ax = Math.Abs(x.Number)
                Dim r = If(k >= 0, Math.Floor(ax * m + 0.5) / m, Math.Floor(ax / m + 0.5) * m)
                Return Value.Of(If(x.Number < 0, -r, r))
            Case Else                                   ' SUM AVG MIN MAX
                Dim sum As Double = 0, min = Double.PositiveInfinity, max = Double.NegativeInfinity
                Dim count = 0
                For Each arg In args
                    Dim range = TryCast(arg, CellRange)
                    Dim values = If(range IsNot Nothing, range.Cells.Select(Function(i) cells(i)), {arg.Eval(cells)})
                    For Each v In values
                        If v.IsError Then Return v
                        sum += v.Number
                        min = Math.Min(min, v.Number)
                        max = Math.Max(max, v.Number)
                        count += 1
                    Next
                Next
                Select Case name
                    Case "SUM" : Return Value.Of(sum)
                    Case "AVG" : Return If(count = 0, Value.Fail(ErrorCode.DivZero), Value.Of(sum / count))
                    Case "MIN" : Return Value.Of(If(count = 0, 0, min))
                    Case "MAX" : Return Value.Of(If(count = 0, 0, max))
                    Case Else : Throw New FormatException($"unknown function {name}")
                End Select
        End Select
    End Function
End Class

''' <summary>Recursive-descent parser for one formula (the grammar in the task README).</summary>
Public NotInheritable Class Parser
    Private ReadOnly text As String, index As Dictionary(Of (Integer, Integer), Integer), deps As List(Of Integer)
    Private pos As Integer = 1                         ' after the formula's leading "="

    Public Sub New(text As String, index As Dictionary(Of (Integer, Integer), Integer), deps As List(Of Integer))
        Me.text = text
        Me.index = index
        Me.deps = deps
    End Sub

    Public Function ParseFormula() As Node
        Dim node = ParseCompare()
        If Peek() <> ChrW(0) Then Throw New FormatException($"unexpected text in formula: {text}")
        Return node
    End Function

    Private Function ParseCompare() As Node
        Dim a = ParseAdditive()
        SkipSpaces()
        For Each op In {"<=", ">=", "<>", "<", ">", "="}
            If String.CompareOrdinal(text, pos, op, 0, op.Length) = 0 Then
                pos += op.Length
                Return New Compare(op, a, ParseAdditive())
            End If
        Next
        Return a
    End Function

    Private Function ParseAdditive() As Node
        Dim a = ParseTerm()
        Do While Peek() = "+"c OrElse Peek() = "-"c
            Dim op = text(pos)
            pos += 1
            a = New Binary(op, a, ParseTerm())
        Loop
        Return a
    End Function

    Private Function ParseTerm() As Node
        Dim a = ParseUnary()
        Do While Peek() = "*"c OrElse Peek() = "/"c
            Dim op = text(pos)
            pos += 1
            a = New Binary(op, a, ParseUnary())
        Loop
        Return a
    End Function

    Private Function ParseUnary() As Node
        If Peek() = "-"c Then
            pos += 1
            Return New Neg(ParseUnary())
        End If
        Dim p = ParsePrimary()
        If Peek() = "^"c Then
            pos += 1
            Return New Binary("^"c, p, ParseUnary())      ' right-associative, exponent may be negated
        End If
        Return p
    End Function

    Private Function ParsePrimary() As Node
        Dim c = Peek()
        If c = "("c Then
            pos += 1
            Dim inner = ParseCompare()
            Expect(")"c)
            Return inner
        End If
        If Char.IsAsciiDigit(c) Then
            Dim start = pos
            Do While pos < text.Length AndAlso (Char.IsAsciiDigit(text(pos)) OrElse text(pos) = "."c)
                pos += 1
            Loop
            Return New Num(Double.Parse(text.Substring(start, pos - start), CultureInfo.InvariantCulture))
        End If
        If Char.IsAsciiLetterUpper(c) Then
            Dim start = pos
            Do While pos < text.Length AndAlso Char.IsAsciiLetterUpper(text(pos))
                pos += 1
            Loop
            Dim name = text.Substring(start, pos - start)
            If Peek() = "("c Then                        ' a name followed by "(" is a function
                pos += 1
                Dim args As New List(Of Node) From {ParseArg()}
                Do While Peek() = ","c
                    pos += 1
                    args.Add(ParseArg())
                Loop
                Expect(")"c)
                Return New [Call](name, args.ToArray())
            End If
            pos = start
            Dim cell As Integer
            If index.TryGetValue(ReadRef(False), cell) Then
                deps.Add(cell)
                Return New Ref(cell)
            End If
            Return New Ref(-1)
        End If
        Throw New FormatException($"unexpected character in formula: {text}")
    End Function

    ''' <summary>arg = ref ":" ref | compare</summary>
    Private Function ParseArg() As Node
        SkipSpaces()
        Dim start = pos
        If Char.IsAsciiLetterUpper(Peek()) Then
            Dim first = ReadRef(True)
            If first.Item2 > 0 AndAlso Peek() = ":"c Then
                pos += 1
                SkipSpaces()
                Dim second = ReadRef(False)
                Dim cells As New List(Of Integer)()
                For r = Math.Min(first.Item2, second.Item2) To Math.Max(first.Item2, second.Item2)
                    For col = Math.Min(first.Item1, second.Item1) To Math.Max(first.Item1, second.Item1)
                        Dim cell As Integer
                        If index.TryGetValue((col, r), cell) Then cells.Add(cell)
                    Next
                Next
                deps.AddRange(cells)
                Return New CellRange(cells.ToArray())
            End If
        End If
        pos = start
        Return ParseCompare()
    End Function

    ''' <summary>Reads column letters and a row number. With allowName, returns row 0 if no digits follow.</summary>
    Private Function ReadRef(allowName As Boolean) As (Integer, Integer)
        Dim start = pos
        Do While pos < text.Length AndAlso Char.IsAsciiLetterUpper(text(pos))
            pos += 1
        Loop
        Dim col = Program.ColumnNumber(text.Substring(start, pos - start))
        Dim digits = pos
        Do While pos < text.Length AndAlso Char.IsAsciiDigit(text(pos))
            pos += 1
        Loop
        If pos = digits Then
            If allowName Then Return (col, 0)
            Throw New FormatException($"bad cell reference in formula: {text}")
        End If
        Return (col, Integer.Parse(text.Substring(digits, pos - digits), CultureInfo.InvariantCulture))
    End Function

    Private Function Peek() As Char
        SkipSpaces()
        Return If(pos < text.Length, text(pos), ChrW(0))
    End Function

    Private Sub SkipSpaces()
        Do While pos < text.Length AndAlso text(pos) = " "c
            pos += 1
        Loop
    End Sub

    Private Sub Expect(c As Char)
        If Peek() <> c Then Throw New FormatException($"expected '{c}' in formula: {text}")
        pos += 1
    End Sub
End Class

Module Program
    Public Function ColumnNumber(letters As String) As Integer
        Dim n = 0
        For Each ch In letters
            n = n * 26 + AscW(ch) - AscW("A"c) + 1
        Next
        Return n
    End Function

    ''' <summary>C's %.10g; 0 and -0 both print as "0"; errors print as their name.</summary>
    Private Function Format(v As Value) As String
        Select Case v.Err
            Case ErrorCode.Cycle : Return "#CYCLE"
            Case ErrorCode.DivZero : Return "#DIV/0"
            Case ErrorCode.Num : Return "#NUM"
            Case Else : Return If(v.Number = 0, "0", v.Number.ToString("g10", CultureInfo.InvariantCulture))
        End Select
    End Function

    Sub Main(args As String())
        ' Pass 1: refs and contents, in file order.
        Dim letters As New List(Of String)(), cols As New List(Of Integer)(), rows As New List(Of Integer)()
        Dim contents As New List(Of String)()
        Dim index As New Dictionary(Of (Integer, Integer), Integer)()
        For Each line In File.ReadLines(args(0))
            Dim eq = line.IndexOf("="c)
            Dim digits = line.IndexOfAny("0123456789".ToCharArray())
            Dim col = ColumnNumber(line.Substring(0, digits))
            Dim row = Integer.Parse(line.Substring(digits, eq - digits), CultureInfo.InvariantCulture)
            index((col, row)) = letters.Count
            letters.Add(line.Substring(0, digits))
            cols.Add(col)
            rows.Add(row)
            contents.Add(line.Substring(eq + 1))
        Next
        Dim n = letters.Count

        ' Pass 2: parse. Number cells get their value now; formula cells a tree and dependency list.
        Dim values(n - 1) As Value
        Dim formulas(n - 1) As Node
        Dim dependents(n - 1) As List(Of Integer)       ' formula cell -> formula cells that mention it
        Dim pending(n - 1) As Integer                   ' formula dependencies not yet evaluated
        Dim formulaCount = 0
        For i = 0 To n - 1
            Dim c = contents(i)
            If Not c.StartsWith("="c) Then
                values(i) = Value.Of(Double.Parse(c, CultureInfo.InvariantCulture))
                Continue For
            End If
            formulaCount += 1
            Dim deps As New List(Of Integer)()
            formulas(i) = New Parser(c, index, deps).ParseFormula()
            For Each d In deps
                If contents(d).StartsWith("="c) Then
                    If dependents(d) Is Nothing Then dependents(d) = New List(Of Integer)()
                    dependents(d).Add(i)
                    pending(i) += 1
                End If
            Next
        Next

        ' Kahn's algorithm over the formula cells; evaluate each cell as it leaves the queue.
        Dim queue As New Queue(Of Integer)()
        For i = 0 To n - 1
            If formulas(i) IsNot Nothing AndAlso pending(i) = 0 Then queue.Enqueue(i)
        Next
        Dim evaluated(n - 1) As Boolean
        Do While queue.Count > 0
            Dim i = queue.Dequeue()
            values(i) = formulas(i).Eval(values)
            evaluated(i) = True
            If dependents(i) IsNot Nothing Then
                For Each d In dependents(i)
                    pending(d) -= 1
                    If pending(d) = 0 Then queue.Enqueue(d)
                Next
            End If
        Loop
        Dim cycles = 0
        For i = 0 To n - 1
            If formulas(i) IsNot Nothing AndAlso Not evaluated(i) Then
                values(i) = Value.Fail(ErrorCode.Cycle)
                cycles += 1
            End If
        Next

        ' Output.
        Dim sb As New StringBuilder()
        sb.Append($"cells={n}{vbLf}formulas={formulaCount}{vbLf}errors={values.Count(Function(v) v.IsError)}{vbLf}cycles={cycles}{vbLf}")
        For i = 0 To n - 1 Step 97
            sb.Append($"cell {letters(i)}{rows(i)} {Format(values(i))}{vbLf}")
        Next
        For Each column In Enumerable.Range(0, n).GroupBy(Function(i) cols(i)).OrderBy(Function(g) g.Key)
            Dim sum As Double = 0
            Dim errors = 0
            For Each i In column.OrderBy(Function(j) rows(j))
                If values(i).IsError Then errors += 1 Else sum += values(i).Number
            Next
            sb.Append($"col {letters(column.First())} {Format(Value.Of(sum))} {errors}{vbLf}")
        Next
        Console.Out.Write(sb.ToString())
    End Sub
End Module
