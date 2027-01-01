# pc-agent — Pally on the Windows PC

## Setup (once)
1. Clone this repo or download `pc-agent.ps1`.
2. Open PowerShell in the folder and run:
   `powershell -ExecutionPolicy Bypass -File .\pc-agent.ps1`

## Actions
- shell: run a PowerShell command
- shot: screenshot of the screen
- list: list a folder
- read: read the top of a file
- info: PC summary (CPU, GPU, RAM, disks)
- download: download a URL to a path

Commands go in commands.json; results come back on the ntfy topic.
