#!/usr/bin/env node
// =============================================================================
// ForceGuard Tiny (2-Region) - Cross-Platform Operations Runner
// Dispatches npm lifecycle commands to PowerShell (.ps1) on Windows or bash (.sh) on Unix
// =============================================================================

const { spawn, spawnSync } = require('child_process');
const path = require('path');

const action = process.argv[2] || 'help';
const extraArgs = process.argv.slice(3);
const isWin = process.platform === 'win32';
const projectRoot = path.resolve(__dirname, '..');

function resolvePowerShell() {
  const probe = spawnSync('pwsh', ['-Version'], { stdio: 'ignore' });
  return probe.status === 0 ? 'pwsh' : 'powershell';
}

const psBin = isWin ? resolvePowerShell() : null;

const commands = {
  deploy: {
    win: { cmd: psBin, args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(projectRoot, 'deploy.ps1')] },
    unix: { cmd: 'bash', args: [path.join(projectRoot, 'deploy.sh')] }
  },
  teardown: {
    win: { cmd: psBin, args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(projectRoot, 'teardown.ps1')] },
    unix: { cmd: 'bash', args: [path.join(projectRoot, 'teardown.sh')] }
  },
  sleep: {
    win: { cmd: psBin, args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(projectRoot, 'sleep.ps1')] },
    unix: { cmd: 'bash', args: [path.join(projectRoot, 'sleep.sh')] }
  },
  wakeup: {
    win: { cmd: psBin, args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(projectRoot, 'wakeup.ps1')] },
    unix: { cmd: 'bash', args: [path.join(projectRoot, 'wakeup.sh')] }
  },
  verify: {
    win: { cmd: psBin, args: ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(__dirname, 'verify.ps1')] },
    unix: { cmd: 'bash', args: [path.join(__dirname, 'verify.sh')] }
  }
};

if (!commands[action]) {
  console.log(`
ForceGuard Tiny (2-Region) - Cross-Platform Runner

Usage (with estimated times):
  npm run deploy    (~4-6 min)   Provision 2-region AWS stack + build UI + verify
  npm run verify    (~15-25 sec) Audit 2-region resources + EventBridge->S3 smoke test
  npm run sleep     (~30-60 sec) Stop EC2 host (drops cost to ~$2.98/mo)
  npm run wakeup    (~60-90 sec) Start EC2 host & wait for SSM Online
  npm run teardown  (~4-6 min)   Drain S3 + destroy all resources ($0.00 cost)
`);
  process.exit(0);
}

const target = isWin ? commands[action].win : commands[action].unix;
const child = spawn(target.cmd, [...target.args, ...extraArgs], {
  stdio: 'inherit',
  cwd: projectRoot,
  shell: false
});

child.on('exit', (code) => {
  process.exit(code || 0);
});
