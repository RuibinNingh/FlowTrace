#include <iostream>
#include <string>

#include "integrity.h"

// Exercises the exact runner source without Flutter.
int wmain(int argc, wchar_t** argv) {
  if (argc == 1) {
    std::cout << (RunsBelowNormalIntegrity() ? "low" : "normal") << std::endl;
    return 0;
  }
  return argc == 2 && PrepareUpdateDirectory(argv[1]) ? 0 : 1;
}
