git config --show-origin --get core.whitespace
git config --show-origin --get core.autocrlf
git ls-files --eol -- README-portability.md force-clean.ps1 sbom.vcxproj test-visualstudio.ps1
git -c core.whitespace=blank-at-eol,blank-at-eof,space-before-tab,cr-at-eol diff --check
git config --local core.whitespace "blank-at-eol,blank-at-eof,space-before-tab,cr-at-eol"
git diff --check
git diff --cached --check
