' Task: invoice - a month-end invoice run with exact money arithmetic.
' Third-party variant data-csvhelper: the five input files are read with CsvHelper 34 (CsvReader,
' header row skipped, each record as a String()) instead of String.Split. Everything else is the
' stdlib row.
'
' Approach: reads customers, products, tax rates, discount tiers and order lines with CsvHelper, prices every accepted order line, groups the lines
' into one invoice per customer (ascending customer id) and writes the invoices file plus a
' stdout summary.
'
' VB.NET notes: money is Decimal, VB's built-in exact base-10 type (the same System.Decimal as C#;
' literals carry the D suffix). "1907.4015" parses to exactly 1907.4015, and every product, sum
' and division by 10000 below is exact. The spec's half-up roundings are
' Math.Round(x, digits, MidpointRounding.AwayFromZero): every value here is >= 0, where "away from
' zero" is "half-up" (VB's CDec/CLng and Math.Round's default round half to even, which would be
' wrong). Output formatting uses the invariant culture ("0.00" / "0.0000"). The orders file
' is streamed record by record; the invoices go through one buffered StreamWriter with "\n"
' line ends.
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports CsvHelper

Module Program
    ''' <summary>One accepted, priced order line.</summary>
    Private Structure Line
        Public OrderId As String, Sku As String, Qty As Integer, Price As Decimal, Bp As Integer, Amount As Decimal, TaxClass As Char
    End Structure

    Private ReadOnly Inv As CultureInfo = CultureInfo.InvariantCulture

    ''' <summary>The fields of every data row (the header line is skipped), read lazily.</summary>
    Private Iterator Function Rows(path As String) As IEnumerable(Of String())
        Using csv = CsvReader.FromFile(path, New CsvReaderOptions With {.Separator = ","c, .HasHeader = True})
            ' CsvRow (what For Each would give) is a ref struct, which VB cannot use: read field by field.
            Do While csv.Read()
                Dim fields(csv.FieldCount - 1) As String
                For i = 0 To fields.Length - 1
                    fields(i) = csv.GetString(i)
                Next
                Yield fields
            Loop
        End Using
    End Function

    Private Function Money(d As Decimal) As String
        Return d.ToString("0.00", Inv)
    End Function

    Sub Main(args As String())
        Dim customers As New Dictionary(Of String, (Name As String, Region As String))()
        For Each f In Rows(args(0))
            customers(f(0)) = (f(1), f(2))
        Next
        Dim products As New Dictionary(Of String, (Price As Decimal, TaxClass As Char))()
        For Each f In Rows(args(1))
            products(f(0)) = (Decimal.Parse(f(2), Inv), f(3)(0))
        Next
        Dim rates As New Dictionary(Of String, Integer)()           ' "<region>|<class>" -> basis points
        For Each f In Rows(args(3))
            rates(f(0) & "|" & f(1)) = Integer.Parse(f(2), Inv)
        Next
        ' Discount tiers, largest threshold first: the first tier with min_qty <= qty applies.
        Dim tiers = Rows(args(4)).Select(Function(f) (MinQty:=Integer.Parse(f(0), Inv), Bp:=Integer.Parse(f(1), Inv))).
                                  OrderByDescending(Function(t) t.MinQty).ToArray()

        ' Accepted lines per customer, in file order.
        Dim lines As New Dictionary(Of String, List(Of Line))()
        Dim rejected As Long = 0
        For Each f In Rows(args(2))
            Dim cid = f(2), sku = f(3)
            Dim qty = Integer.Parse(f(4), Inv)
            Dim product As (Price As Decimal, TaxClass As Char) = Nothing
            If Not customers.ContainsKey(cid) OrElse Not products.TryGetValue(sku, product) OrElse qty < 1 OrElse qty > 999 Then
                rejected += 1
                Continue For
            End If
            Dim bp = 0
            For Each tier In tiers
                If qty >= tier.MinQty Then
                    bp = tier.Bp
                    Exit For
                End If
            Next
            Dim gross = qty * product.Price                                                        ' exact, 4 decimals
            Dim discount = Math.Round(gross * bp / 10000D, 4, MidpointRounding.AwayFromZero)        ' half-up to 1/10000
            Dim amount = Math.Round(gross - discount, 2, MidpointRounding.AwayFromZero)             ' half-up to cents
            Dim list As List(Of Line) = Nothing
            If Not lines.TryGetValue(cid, list) Then
                list = New List(Of Line)()
                lines(cid) = list
            End If
            list.Add(New Line With {.OrderId = f(0), .Sku = sku, .Qty = qty, .Price = product.Price, .Bp = bp,
                                    .Amount = amount, .TaxClass = product.TaxClass})
        Next

        Dim invoices As Long = 0, accepted As Long = 0
        Dim grandSub As Decimal = 0, grandTax As Decimal = 0
        Dim largestId = "", largestTotal As Decimal = -1
        Using output As New StreamWriter(args(5), False, New UTF8Encoding(False), 1 << 16) With {.NewLine = vbLf}
            For Each cid In lines.Keys.OrderBy(Function(k) k, StringComparer.Ordinal)   ' ASCII ids: ordinal = byte order
                Dim customer = customers(cid)
                invoices += 1
                output.WriteLine($"INVOICE|{invoices}|{cid}|{customer.Name}|{customer.Region}")
                Dim taxableS As Decimal = 0, taxableR As Decimal = 0
                For Each l In lines(cid)
                    output.WriteLine($"LINE|{l.OrderId}|{l.Sku}|{l.Qty}|{l.Price.ToString("0.0000", Inv)}|{l.Bp}|{Money(l.Amount)}")
                    If l.TaxClass = "S"c Then taxableS += l.Amount Else taxableR += l.Amount
                    accepted += 1
                Next
                Dim subtotal = taxableS + taxableR
                output.WriteLine($"SUBTOTAL|{Money(subtotal)}")
                Dim tax As Decimal = 0
                For Each part In {(Cls:="S", Taxable:=taxableS), (Cls:="R", Taxable:=taxableR)}
                    Dim rate = rates(customer.Region & "|" & part.Cls)
                    Dim t = Math.Round(part.Taxable * rate / 10000D, 2, MidpointRounding.AwayFromZero)   ' per class
                    tax += t
                    output.WriteLine($"TAX|{part.Cls}|{rate}|{Money(part.Taxable)}|{Money(t)}")
                Next
                Dim total = subtotal + tax
                output.WriteLine($"TOTAL|{Money(total)}")
                output.WriteLine("END")
                grandSub += subtotal
                grandTax += tax
                If total > largestTotal Then                     ' first (lowest id) wins ties
                    largestTotal = total
                    largestId = cid
                End If
            Next
            output.WriteLine($"GRAND|{invoices}|{accepted}|{Money(grandSub)}|{Money(grandTax)}|{Money(grandSub + grandTax)}")
        End Using

        Console.Out.Write($"customers={customers.Count}" & vbLf & $"invoices={invoices}" & vbLf & $"lines={accepted}" & vbLf &
                          $"rejected={rejected}" & vbLf & $"subtotal={Money(grandSub)}" & vbLf & $"tax={Money(grandTax)}" & vbLf &
                          $"total={Money(grandSub + grandTax)}" & vbLf & $"largest={largestId}|{Money(largestTotal)}" & vbLf)
    End Sub
End Module
