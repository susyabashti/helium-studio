#!/bin/bash
# What a Mac needs before it can build Helium.
set -e
sw_vers
xcodebuild -version
xcrun metal --version || xcodebuild -downloadComponent MetalToolchain
