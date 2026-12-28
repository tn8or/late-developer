# The Mac that runs the iPhone tests

The app's tests in the iPhone simulator (*iPhone tests*, `.github/workflows/iphone-tests.yml`) run on a Mac of the project's own, through a GitHub self-hosted runner. GitHub's own Macs have three cores, and the simulator froze about one run in four there (LATE-128).

The check is a warning only. When that Mac is asleep, or its runner user isn't logged in, the run waits and starts when the Mac is back.

## What keeps that Mac safe

The repository is public, and a self-hosted runner runs whatever a workflow tells it to. Three things stand between a stranger and that Mac, and the first is the one that counts:

1. **GitHub asks before it runs anything from outside.** Under *Settings → Actions → General → Approval for running fork pull request workflows from contributors*, choose the strictest setting, approval for all external contributors. A pull request from a fork can rewrite any workflow file, so nothing written in a workflow can stop it. Only this setting does. Never approve such a run without reading what the pull request does to `.github/` and `ci/`.
2. **The workflow only starts on a push.** Only people who can push to this repository can start it. A pull request from a branch in this repository still shows the run, because it is the same commit.
3. **The runner is a macOS user of its own**, and the other users' home folders are closed to it. The job's first step checks that, before any code from the repository runs, and stops if it can read into another user's home.

Everyone who can push a branch here can run code on that Mac as the runner user. Keep that list short.

## Setting it up

On the Mac, as its owner:

1. In *System Settings → Users & Groups*, add a user of the kind **Standard**, for example `runner`. Not an administrator.
2. Close your own home folder to other users. By default they can list it and read what is not in Desktop, Documents, Pictures and the like:

   ```sh
   chmod 700 ~
   ```

   If the Mac has more users, each of them does the same, or the job's first step stops the run.

3. On GitHub, open *Settings → Actions → Runners → New self-hosted runner* and choose macOS and ARM64. The page shows a few commands with a token that works for one hour. Run them as the runner user, not as yourself:

   ```sh
   sudo -iu runner
   # now paste the "Download" and "Configure" commands from the page; accept the suggested names and labels
   ```

4. Log in as the runner user on the Mac's screen (fast user switching will do), open Terminal and start the runner as a service, so it comes back by itself:

   ```sh
   cd ~/actions-runner && ./svc.sh install && ./svc.sh start
   ```

   Leave that user logged in. The service belongs to its login, and the simulator needs one too. After a restart of the Mac, log that user in again.
5. Still as the runner user, open Xcode once, so it can finish setting up and make the simulators.

Then start *iPhone tests* by hand under *Actions*. Its first step says whether the runner can read somebody else's home folder.

## Taking it away

As the runner user: `cd ~/actions-runner && ./svc.sh stop && ./svc.sh uninstall`, then remove the runner under *Settings → Actions → Runners*, and delete the macOS user.
