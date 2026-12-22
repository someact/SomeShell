cmake_minimum_required(VERSION 3.20)
project(someweb LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 6.6 REQUIRED COMPONENTS Core Gui Qml Quick Network WebEngineQuick)
find_package(LayerShellQt 6 REQUIRED)

add_executable(someweb src/main.cpp src/host.cpp src/host.hpp src/levels.cpp src/levels.hpp src/someweb.qrc)
target_compile_options(someweb PRIVATE -Wall -Wextra -O2)
target_link_libraries(someweb PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Network Qt6::WebEngineQuick LayerShellQt::Interface)
