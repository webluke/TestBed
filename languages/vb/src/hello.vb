' Task: hello - print one line. Measures runtime start-up, baseline memory and artifact size.
'
' VB.NET notes: a Module with Sub Main, compiled to CIL and run on the CoreCLR JIT runtime, like C#.
' VB programs additionally load Microsoft.VisualBasic.Core.dll (part of the shared framework).
Module Program
    Sub Main()
        Console.WriteLine("Hello, World!")
    End Sub
End Module
