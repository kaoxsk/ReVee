cmake_minimum_required(VERSION 3.16)

project(veesem_ios LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)

set(VEESEM_CORE_ONLY ON CACHE BOOL "" FORCE)

add_subdirectory(.. veesem-build)

add_executable(veesem_ios MACOSX_BUNDLE
  main.mm
  ReVeeIcon.png
)

set_source_files_properties(ReVeeIcon.png PROPERTIES
  MACOSX_PACKAGE_LOCATION "Resources"
)

target_link_libraries(veesem_ios PRIVATE
  veesem_core
  "-framework UIKit"
  "-framework Foundation"
  "-framework CoreGraphics"
  "-framework QuartzCore"
  "-framework UniformTypeIdentifiers"
  "-framework AVFoundation"
  "-framework PhotosUI"
  "-framework Photos"
)

set_target_properties(veesem_ios PROPERTIES
  MACOSX_BUNDLE TRUE
  MACOSX_BUNDLE_BUNDLE_NAME "ReVee"
  MACOSX_BUNDLE_ICON_FILE "ReVeeIcon.png"
  MACOSX_BUNDLE_GUI_IDENTIFIER "com.kaoxsk.veesem"
  MACOSX_BUNDLE_BUNDLE_VERSION "1"
  MACOSX_BUNDLE_SHORT_VERSION_STRING "0.1"
  OUTPUT_NAME "ReVee"
  XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "com.kaoxsk.veesem"
  XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO"
  XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
)
