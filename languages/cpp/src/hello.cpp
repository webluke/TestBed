// Task: hello - print one line. Measures process start-up cost and the minimum binary size.
//
// Uses <iostream>, the idiomatic C++ way, so the measurement includes the cost of
// initialising the iostream library (static constructors for std::cout and friends).
#include <iostream>

int main()
{
    std::cout << "Hello, World!\n";
}
