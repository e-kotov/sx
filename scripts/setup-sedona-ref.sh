#!/bin/bash
# Initialize sedona-db reference submodule
git submodule update --init --depth 1 .sync/sedona-db
echo "SedonaDB reference initialized at .sync/sedona-db"
echo "Current commit: $(cd .sync/sedona-db && git rev-parse HEAD)"
