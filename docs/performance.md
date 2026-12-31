# Resource observations

A first manual check on Apple silicon, 8 GB RAM, macOS 27.2.1. Turnleaf 1.5.0 was built with Swift optimizations and opened an existing conversation. ChatGPT for Mac, which hosts the official Codex interface on this machine, was running an active work session. The standalone Codex desktop app was not installed.

| Main process | Memory readings (MB) | CPU readings (%) |
| --- | --- | --- |
| Turnleaf | 47.8, 47.5, 47.4 | 1.0, 0.0, 0.0 |
| ChatGPT | 274.2, 271.0, 271.4 | 0.7, 1.1, 1.1 |

These are separate snapshots from Activity Monitor's Memory and CPU tabs. Both rows exclude helper processes, renderers, CLI servers and tools. The workloads differ, so these numbers cannot establish a speedup, battery savings or a total memory ratio. No model requests were made from Turnleaf for the measurement.

## How to compare on your Mac

1. Record your hardware, operating system, CLI version and both client versions. Close unrelated tasks. Use one client at a time with the same local conversation and window size.
2. Wait 60 seconds after opening the conversation. Record the main process and all identifiable helpers in Activity Monitor every five seconds for one minute. Keep CPU and Memory observations separate. Note any shared processes.
3. Repeat with the same scroll and search sequence in each client. Run three rounds in alternating order and report medians and ranges for each scenario.
4. Redact personal project names, paths, and chat text before sharing results. Explain how you counted shared processes.
