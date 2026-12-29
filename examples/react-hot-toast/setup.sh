#!/bin/sh
# usage: setup.sh DIR REACT_VERSION   builds the library at e725d38 with that React
set -e
mkdir -p $1 && cp repro.mjs $1/ && cd $1
[ -d src ] || { git clone -q https://github.com/timolins/react-hot-toast src; git -C src checkout -q e725d38e0faec05f7b8fb10644b616ef978d2f4d; }
echo '{"type":"module","private":true}' > package.json
npm install -s --ignore-scripts react@$2 react-dom@$2 goober@2.1.16 csstype jsdom @sinonjs/fake-timers esbuild@0.25.0 >/dev/null
node node_modules/esbuild/install.js 2>/dev/null || true
npx --no-install esbuild src/src/index.ts --bundle --format=esm --platform=neutral --jsx=transform --external:react --external:react-dom --external:goober --outfile=build/index.mjs --log-level=warning
