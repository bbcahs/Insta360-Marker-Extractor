================================================================================
INSTA360 MARKER EXTRACTOR (Windows 10 / Windows 11)
================================================================================
Extracts in-camera highlight tags and GPS Remote "Mark" button timestamps from
Insta360 video files—including both 360 (.insv) and Single-Lens flat (.mp4)
recordings—without requiring Insta360 Studio or third-party software.

--------------------------------------------------------------------------------
1. INCLUDED FILES
--------------------------------------------------------------------------------
  Run_Extractor.bat         Double-click this file to launch the tool.
  Extract-InsvMarkers.ps1   The PowerShell engine that reads the video metadata.
  README.txt                This instruction file.
  Extract_Results\          Automatically created when markers are found; stores
                            one <video_filename>.txt file per marked video.

--------------------------------------------------------------------------------
2. HOW TO USE
--------------------------------------------------------------------------------
1. Extract or copy all files into any folder on your Windows PC (for example,
   C:\Tools\InstaExtract). Keep all files together in the same folder.
2. Double-click "Run_Extractor.bat".
   (Note: If Windows SmartScreen asks for confirmation on a downloaded .bat
   file, click "More info" -> "Run anyway".)
3. A standard Windows File Explorer window will open at "This PC". You can use
   it in two ways:

   A) SCAN SPECIFIC FILES:
      Navigate to your footage folder, select one or multiple .mp4 / .insv
      files (hold Ctrl or Shift to select multiple), and click "Open".

   B) SCAN AN ENTIRE FOLDER & ALL SUBFOLDERS:
      Double-click INTO the parent folder you want to scan, leave the File name
      box set to "SCAN_THIS_FOLDER", and click "Open". The script will crawl
      every subfolder automatically.

4. Wait for the progress bar to finish. Even across hundreds of multi-gigabyte
   videos or network shares, scanning takes only seconds because the script
   reads only the small metadata trailer at the end of each file.
5. Open the "Extract_Results" subfolder next to the script to view your
   extracted HH:MM:SS.mmm timestamps. (Videos with zero markers are skipped.)

--------------------------------------------------------------------------------
3. NOTES & LIMITATIONS
--------------------------------------------------------------------------------
- Works on unedited original camera files (.insv and Single-Lens .mp4). If a
  video has already been exported or re-encoded by an editor, the camera's
  metadata trailer is stripped and markers can no longer be extracted.
- Low-resolution proxy files (.lrv) and secondary lens tracks (_10_*.insv) are
  automatically ignored to prevent duplicate results.

--------------------------------------------------------------------------------
4. NO WARRANTY / NO SUPPORT DISCLAIMER
--------------------------------------------------------------------------------
This utility is provided "AS IS", without warranty of any kind, express or
implied. It is a community-created script and comes with no technical support.
It opens your video files in read-only mode and never modifies your original
footage, but you assume all responsibility for its use.

--------------------------------------------------------------------------------
5. AI CUSTOMIZATION PROMPT (TAKE OWNERSHIP & MODIFY THIS TOOL)
--------------------------------------------------------------------------------
Want to customize this tool (for example, export markers as CSV/EDL files for
DaVinci Resolve or Premiere Pro, change output folders, or combine all results
into a single master list)? Copy and paste the prompt below—along with the
contents of "Extract-InsvMarkers.ps1"—into ChatGPT, Gemini, Claude, or Copilot:

--- BEGIN PROMPT ---
I have a standalone Windows PowerShell utility ("Extract-InsvMarkers.ps1",
launched via a .bat file) that extracts highlight/GPS-remote timestamps from
Insta360 video files (.insv and Single-Lens .mp4). I want to take ownership of
this script and customize it for my workflow.

How the script works technically:
- Runs in Single-Threaded Apartment (-STA) mode so Windows Explorer dialogs
  work cleanly with both local drives and unmapped UNC network shares.
- Opens at "This PC" (::{20D04FE0-3AEA-1069-A2D8-08002B30309D}) and supports
  both multi-file selection and recursive folder scanning ("SCAN_THIS_FOLDER*").
- Reads files in read-only mode, jumping directly to the Insta360 binary
  trailer (at EOF for .insv files, or inside the top-level 'inst' MP4 atom for
  Single-Lens .mp4 files).
- Supports both Insta360 V3 trailers (reading Type 10 / 0x0A marker groups from
  the trailing V3 directory table) and legacy V1/V2 trailers (FrameType 6).
- Saves <sourcefile>.txt files into an "Extract_Results" subfolder relative to
  $PSScriptRoot.

Whenever I ask for changes or new features, please always provide the complete,
ready-to-paste updated "Extract-InsvMarkers.ps1" file rather than partial code
snippets. Here is my current script:

[PASTE CONTENTS OF Extract-InsvMarkers.ps1 HERE]
--- END PROMPT ---
================================================================================
