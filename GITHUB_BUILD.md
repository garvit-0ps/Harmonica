# Build Harmonica Alpha with GitHub

## Upload
1. Extract harmonica.zip on your PC.
2. Sign in at github.com, click **+**, then **New repository**. Name it `harmonica`, choose **Public**, tick **Add a README file**, create it.
3. Click **Add file > Upload files**. Open the extracted `harmonica` folder, select everything inside (Ctrl+A) and drag it onto the page.
4. Click **Commit changes**.
5. Check that `pubspec.yaml` is on the front page and `.github/workflows/build.yml` exists.
   If the workflow is missing: **Add file > Create new file**, name it `.github/workflows/build.yml`, paste the file's contents, commit.

## Build
Open the **Actions** tab. A build starts after a commit. To start one yourself: select **Build Harmonica Alpha for Windows**, then **Run workflow**.
A green tick means the build and automated tests passed. A red cross means it failed: open the run, click the failed step, copy the error.

## Download
Open the green run, scroll to **Artifacts**, click **Harmonica-Alpha-windows-x64**. You must be signed in. GitHub deletes it after a while (90 days by default).

## Pendrive
Plug in the drive, open File Explorer, drag the downloaded ZIP onto the drive, wait for copying to finish, then eject it.
On the other PC, copy the ZIP to the Desktop, right-click, **Extract All**, and run `harmonica.exe`.
The app is unsigned, so Windows may warn you. For your own build: **More info > Run anyway**.
