// Linux reports the explicit loader as /proc/self/exe. Node's fork() and
// launchers must call the wrapper to use this directory's libraries again.
const path = require('node:path');
const launcher = path.resolve(__dirname, '../bin/node');
process.execPath = launcher;
process.argv[0] = launcher;
// Each child wrapper supplies its own preload.
if (process.execArgv[0] === '--require' && process.execArgv[1] === __filename)
  process.execArgv.splice(0, 2);
