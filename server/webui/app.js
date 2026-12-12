#!/usr/bin/env node

const { spawn } = require('child_process');
const path = require('path');

// Use npm script instead of directly invoking the next CLI
// This is more cross-platform compatible (handles .cmd files on Windows)
const child = spawn('npm', ['run', 'dev'], {
  cwd: __dirname,
  stdio: 'inherit',
  shell: true
});

process.on('SIGINT', () => {
  child.kill('SIGINT');
});

process.on('SIGTERM', () => {
  child.kill('SIGTERM');
});

child.on('exit', (code) => {
  process.exit(code);
});