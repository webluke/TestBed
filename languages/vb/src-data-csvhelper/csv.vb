' Task: csv - parse an RFC 4180 file and aggregate rows, quantity and revenue per category and
' revenue per customer, in exact integer cents.
'
' Third-party variant data-csvhelper: CsvHelper 34 instead of VB's TextFieldParser.
'
' Approach: CsvReader.FromFile with CsvReaderOptions (RFC 4180 mode, header row, "," separator;
' line breaks inside quotes are allowed by default). CsvHelper parses the UTF-8 bytes itself and
' handles quoted commas, doubled quotes and line breaks inside quoted fields. ReadHeader +
' GetFieldIndex find the columns; GetString returns each field. Prices are parsed as cents
' ("12.34" -> 1234), never as floating point.
'
' VB.NET notes: CsvHelper is written in C# and used from VB like any .NET library. Categories and customers are ordered with StringComparer.Ordinal (equal to
' UTF-8 byte order for text without astral characters, true for this data).
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports CsvHelper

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

        Using csv = CsvReader.FromFile(args(0), New CsvReaderOptions With {.Separator = ","c, .Mode = CsvMode.Rfc4180, .HasHeader = True})
            csv.ReadHeader()
            Dim ci = csv.GetFieldIndex("category"), qi = csv.GetFieldIndex("quantity"),
                pi = csv.GetFieldIndex("unit_price"), ui = csv.GetFieldIndex("customer"),
                mi = csv.GetFieldIndex("comment")

            Do While csv.Read()
                rows += 1
                If csv.GetString(mi).IndexOfAny({ControlChars.Cr, ControlChars.Lf}) >= 0 Then multiline += 1
                Dim qty = Long.Parse(csv.GetString(qi), CultureInfo.InvariantCulture)
                Dim revenue = qty * Cents(csv.GetString(pi))
                Dim category = csv.GetString(ci), customer = csv.GetString(ui)

                Dim agg As Totals = Nothing
                If Not byCategory.TryGetValue(category, agg) Then
                    agg = New Totals()
                    byCategory.Add(category, agg)
                End If
                agg.Rows += 1
                agg.Quantity += qty
                agg.Revenue += revenue
                byCustomer(customer) = byCustomer.GetValueOrDefault(customer) + revenue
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
