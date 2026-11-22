This Readme explains how to use the Toolset for Automated building of ooRexx
documentation using Jenkins with a client running on a macOS Platform

With "Jenkins" is meant the Web service for building & testing used, to be found under

https://build.oorexx.org/

This folder contains the rexx script BuildandUploadDocs.rex
used by the Jenkins framwork to 
(i) build the ooRexx documentation (if amended) using the existing documentation
build tools, and
(ii) upload the ooRexx documentation to sourceforge.

The script will check and build/upload only documents that have been
amended. Further instructions and requirements are embedded in the script.

Once launched the script will set up its own working environment. 

As of 2023-12-27 the script is using the universal rexx build scripts from
bldoc_orx folder rather than the shell scripts originally used.

As of 2024-09-15 the script accepts two parameters on the command line:
Parameter 1 = sfRoot the root folder for the documentation in svn repository
Parameter 2 = sfdocfolder where to upload the built documentation on source forge

As of 2026-09-06 the script has been modified to use syntax highlighting for code samples

To add a new book to the list of books to be built a change is necessary in two files:
1: in BuildandUploadDocs.rex, in the place where outArray is defined.
Make sure to document any changes in the script itself.
2: The file DocRevisions.txt is created from outArray the first time only, thereafter a
manual change is necessary. For a new document give the revision r1, the script will
compare to the actual revision and update whenever a change to the document is committed.

This script is intended for use by the developers only. Do not try this at home ;-)

SETUP (for a Mac)
--------------------------------------------------

0. All necessary items are found in ooRexxSVN-Code-0/docs/trunk/tools 

1. In Jenkins, create a "Project" called ooRexxdocs-build

2. Copy the contents of the folder oorexxdocs_macOS to /Users/jenkins/workspace/ooRexxdocs-build,
   follow the instructions in the readme.txt file.

3. Copy the items in folder oorexxdocs_Jenkins to ooRexxdocs-build

4. Copy the items in folder bldoc_orx to ooRexxdocs-build

5. Do not forget to INSTALL the Liberation Fonts (step 7 for macOS installation) before building

6. In Jenkins use this url for svn
   https://svn.code.sf.net/p/oorexx/code-0/docs/trunk oorexxdocSVN
   For a Release version use this (or similar)
   https://svn.code.sf.net/p/oorexx/code-0/docs/branches/5.0.0/trunk

7. The Jenkins build steps use the rexx script BuildandUploadDocs.rex
   - The script will build the ooRexx documentation
   - Only books that have been changed will be built
   - PDF and HTML versions of each book is built

8. BuildandUploadDocs.rex uses scp to upload the documentation to Sourceforge
   - The user must have R/W (admin) rights on Sourceforge.
   - Read BuildandUploadDocs.rex itself for more details.

--------------------------------------------------

Final remarks

Do not forget to copy back any changes made to BuildandUploadDocs.rex or any other
item to the tools folder and then to COMMIT the changes. IMPORTANT.

These book are present in the SVN tree but are currently not built:
ooconsole
oorexxrexxgtk
