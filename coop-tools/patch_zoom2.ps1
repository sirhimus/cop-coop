# patch_zoom2.ps1 -- FIX for M22 (RMB zoom without a weapon releases itself ~0.3 s after reaching the maximum).
# Cause (from the [coop-zoom] log): key_press / key_release reach pf_focus_zoom (pf_st_watch re-hooks them on the actor), but key_hold never arrives:
# in solo bind_stalker sets callback.key_hold on the solo hero only, the mp actor has none. pf_focus_zoom keeps the zoom only while on_key_hold arrives (300 ms timeout).
# Fix: the local mp actor gets the same key_hold handler as the solo binder (bind_stalker.actor_binder.lz_nm_key_hold). ASCII only. Backup .bak_zoom2.
$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)
$scr = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray\gamedata\scripts\coop_actor.script'
$anchor = "    coop_weather_start() -- COOP: M40`n"
$add = @'
    -- COOP: M22. The solo hero's binder sets callback.key_hold (bind_stalker), the mp actor never had it, so pf_focus_zoom (and other hold handlers) got no hold events.
    pcall(function()
        self.object:set_callback(callback.key_hold, function(_, dik)
            local h = bind_stalker and bind_stalker.actor_binder and bind_stalker.actor_binder.lz_nm_key_hold
            if h then h(self, dik) end
        end, self)
    end)
'@
$s = $enc.GetString([System.IO.File]::ReadAllBytes($scr))
function CountOf($t, $p) { $i = 0; $c = 0; while (($i = $t.IndexOf($p, $i, [System.StringComparison]::Ordinal)) -ge 0) { $c++; $i += $p.Length }; return $c }
$c1 = CountOf $s $anchor; $c2 = CountOf $s 'COOP: M22. The solo hero'
if ($c1 -ne 1 -or $c2 -ne 0) { Write-Host ("FAIL: anchor={0} already={1} (need 1,0). Nothing written." -f $c1,$c2) -ForegroundColor Red; return }
Write-Host "ok: anchor matches=1"
$add = $add.Replace("`r`n", "`n").TrimEnd("`n") + "`n"
$s = $s.Replace($anchor, $add + $anchor)
Copy-Item $scr ($scr + '.bak_zoom2') -Force
[System.IO.File]::WriteAllBytes($scr, $enc.GetBytes($s))
Write-Host "OK: key_hold callback added for the local actor (backup .bak_zoom2)" -ForegroundColor Green
