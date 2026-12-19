Потеряны коммиты автора в истории основной ветки

Follow-up of kitsession#01 after its review in main (commit 3c7f53994352625141d6ed7b8eef59f10953e7f6).

Criteria:
1. Fixed: [high] Sources/BobukCore/ChildProcess.swift:18 — The Ticket and Spec explicitly require retaining @Dimentium's commits so the PR head is an ancestor of HEAD. The Worker merged gh/pr-5 (967f476, containing eaa235e by Dimentium <dk@lemd.cc>) into cm/kitsession-01 (7144bce -> 2c2d686), but landing onto main squashed the branch into single-parent commit 3c7f539 authored by CM <cm@localhost> (parent e67a996). On main, both `git merge-base --is-ancestor eaa235ecdc42e6f2db81988b4e5609161f1ac3ff HEAD` and `git merge-base --is-ancestor gh/pr-5 HEAD` fail, dropping @Dimentium's commit authorship from main and preventing GitHub from recognizing PR #5 as merged.
2. Fixed: criterion 1 not met: `Sources/BobukCore/ChildProcess.swift`