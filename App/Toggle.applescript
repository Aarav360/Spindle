-- Turntable Toggle: quits Turntable and Kaset if Turntable is running, otherwise opens both.
-- Built by scripts/build-toggle.sh, for a launcher such as Vorssaint's radial menu.
if application id "local.vinylformac.Turntable" is running then
	tell application id "local.vinylformac.Turntable" to quit
	if application id "com.sertacozercan.Kaset" is running then tell application id "com.sertacozercan.Kaset" to quit
else
	do shell script "open -g -b com.sertacozercan.Kaset; open -g -b local.vinylformac.Turntable"
end if
