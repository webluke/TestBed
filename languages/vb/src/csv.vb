' Task: csv - parse an RFC 4180 file and aggregate rows, quantity and revenue per category and
' revenue per customer, in exact integer cents.
'
' Approach: Microsoft.VisualBasic.FileIO.TextFieldParser, the CSV reader in VB's own runtime
' library (Microsoft.VisualBasic.Core, part of the shared framework). With
' HasFieldsEnclosedInQuotes it handles quoted commas, doubled quotes and line breaks inside quoted
' fields; TrimWhiteSpace is switched off so fields come back verbatim. Prices are parsed as cents
' ("12.34" -> 1234), never as floating point.
'
' VB.NET notes: C# has no CSV reader in its base library and carries its own parser; VB gets this
' one from its language runtime. Inside a quoted field TextFieldParser returns line breaks as
' the file has them. Categories and customers are ordered with StringComparer.Ordinal (equal to
' UTF-8 byte order for text without astral characters, true for this data).
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports Microsoft.VisualBasic.FileIO

Module Program
    Private Class Totals
        Public Rows As Long, Quantity As Long, Revenue As Long
    End Class

    Private Function Cents(price As String) As Long
        Dim dot = price.IndexOf("."c)
        Return Long.Parse(price.Substring(0, dot), CultureInfo.InvariantCulture) * 100 +
               Long.Parse(price.Substring(dot + 1), CultureInfo.InvariantCulture)
    End Function

    Private Function Money(c As Long) As String
        Return $"{c \ 100}.{c Mod 100:D2}"
    End Function

    Sub Main(args As String())
        Console.OutputEncoding = Encoding.UTF8

        Dim rows As Long = 0, multiline As Long = 0
        Dim byCategory As New Dictionary(Of String, Totals)()
        Dim byCustomer As New Dictionary(Of String, Long)()

        Using parser As New TextFieldParser(args(0), Encoding.UTF8)
            parser.TextFieldType = FieldType.Delimited
            parser.SetDelimiters(",")
            parser.HasFieldsEnclosedInQuotes = True
            parser.TrimWhiteSpace = False

            Dim header = parser.ReadFields()
            Dim ci = Array.IndexOf(header, "category"), qi = Array.IndexOf(header, "quantity"),
                pi = Array.IndexOf(header, "unit_price"), ui = Array.IndexOf(header, "customer"),
                mi = Array.IndexOf(header, "comment")

            Do Until parser.EndOfData
                Dim rec = parser.ReadFields()
                rows += 1
                If rec(mi).IndexOfAny({ControlChars.Cr, ControlChars.Lf}) >= 0 Then multiline += 1
                Dim qty = Long.Parse(rec(qi), CultureInfo.InvariantCulture)
                Dim revenue = qty * Cents(rec(pi))

                Dim agg As Totals = Nothing
                If Not byCategory.TryGetValue(rec(ci), agg) Then
                    agg = New Totals()
                    byCategory.Add(rec(ci), agg)
                End If
                agg.Rows += 1
                agg.Quantity += qty
                agg.Revenue += revenue
                byCustomer(rec(ui)) = byCustomer.GetValueOrDefault(rec(ui)) + revenue
            Loop
        End Using

        Dim sb As New StringBuilder()
        sb.Append($"rows={rows}" & vbLf & $"multiline={multiline}" & vbLf)
        For Each kv In byCategory.OrderBy(Function(e) e.Key, StringComparer.Ordinal)
            sb.Append($"{kv.Key}|{kv.Value.Rows}|{kv.Value.Quantity}|{Money(kv.Value.Revenue)}" & vbLf)
        Next
        Dim best = byCustomer.OrderByDescending(Function(e) e.Value).ThenBy(Function(e) e.Key, StringComparer.Ordinal).First()
        sb.Append($"top_customer={best.Key}|{Money(best.Value)}" & vbLf)
        Console.Out.Write(sb.ToString())
    End Sub
End Module
