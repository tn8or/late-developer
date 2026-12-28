# The Mac that runs the iPhone tests

The app's tests in the iPhone simulator (*iPhone tests*, `.github/workflows/iphone-tests.yml`) run on a Mac of the project's own, through a GitHub self-hosted runner. GitHub's own Macs have three cores, and the simulator froze about one run in four there (LATE-128).

The check is a warning only. When that Mac is asleep or switched off, the run waits and starts when the Mac is back.

## What keeps that Mac safe

The runner works as the Mac's owner, so a job can read and change everything the owner can. A user of its own was tried first, but its runner only works while that user is logged in on the screen, after every restart.

The repository is public, and a self-hosted runner runs whatever a workflow tells it to. So two things stand between a stranger and that Mac, and the first is the one that counts:

1. **GitHub asks before it runs anything from outside.** Under *Settings → Actions → General → Approval for running fork pull request workflows from contributors*, choose the strictest setting, approval for all external contributors. A pull request from a fork can rewrite any workflow file and point it at this runner, so nothing written in a workflow can stop it. Only this setting does. Never approve such a run without reading what the pull request does to `.github/` and `ci/`. If in doubt, don't approve: the run is not needed to review a pull request.
2. **The workflow only starts on a push.** Only people who can push to this repository can start it. A pull request from a branch in this repository still shows the run, because it is the same commit.

Everyone who can push a branch here can run code on that Mac as its owner. Keep that list short, and take the runner away before the list grows.

## Setting it up

On the Mac, as its owner:

1. Set the approval above first, before the runner is started.
2. On GitHub, open *Settings → Actions → Runners → New self-hosted runner* and choose macOS and ARM64. The page shows a few commands with a token that works for one hour. Run them in a folder that no other runner uses, for example `~/actions-runner-late`, and accept the suggested name and labels.
3. Start the runner as a service, so it comes back by itself after a restart, once the owner has logged in:

   ```sh
   cd ~/actions-runner-late && ./svc.sh install && ./svc.sh start
   ```

Then start *iPhone tests* by hand under *Actions*. Each runner gets a simulator of its own, "Late Developer tests" with the runner's name, which its first run makes. So one that is open in Xcode is left alone, and the Mac can have more than one runner.

## Taking it away

`cd ~/actions-runner-late && ./svc.sh stop && ./svc.sh uninstall`, then remove the runner under *Settings → Actions → Runners*.
