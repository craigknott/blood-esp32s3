idf_component_register(SRCS "main.c" INCLUDE_DIRS "../../build")
add_prebuilt_library(pixel_blood "${CMAKE_CURRENT_LIST_DIR}/../../build/pixel.a")
target_link_libraries(${COMPONENT_LIB} PRIVATE pixel_blood)
