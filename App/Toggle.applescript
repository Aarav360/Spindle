-- Spindle Toggle: quits Spindle and Kaset if Spindle is running, otherwise opens both.
-- Built by scripts/build-toggle.sh, for a launcher such as Vorssaint's radial menu.
if application id "io.github.aarav360.Spindle" is running then
	tell application id "io.github.aarav360.Spindle" to quit
	if application id "com.sertacozercan.Kaset" is running then tell application id "com.sertacozercan.Kaset" to quit
else
	do shell script "open -g -b com.sertacozercan.Kaset; open -g -b io.github.aarav360.Spindle"
end if
