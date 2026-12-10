param([string]$ProjectRoot = 'C:\BanjoProject\BTRecomp')
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath (Join-Path $ProjectRoot 'src\recomp_api.cpp'))) {
    throw "Project source not found under $ProjectRoot. Pass -ProjectRoot with your checkout path."
}
Set-Location -LiteralPath $ProjectRoot
$script:LastLog = $null

function Assert-GameClosed {
    if (Get-Process -Name 'BanjoTooieRecompiled' -ErrorAction SilentlyContinue) {
        throw 'Close the game first, then select this option again.'
    }
}
function Arm-Probe([string]$Name) {
    New-Item -Path $Name -ItemType File -Force | Out-Null
    Write-Host "Created $Name" -ForegroundColor Green
}
function Get-LatestLog {
    if ($script:LastLog -and (Test-Path -LiteralPath $script:LastLog)) {
        return $script:LastLog
    }
    $item = Get-ChildItem -Path . -Filter 'project-a-house-exit-*.log' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $item) { throw 'No house-exit log found. Launch with option 1 first.' }
    return $item.FullName
}

$wallTest = @'
from pathlib import Path
import struct, shutil
p = Path('research/project-a/bt-candidates/14D0.model.btcandidate.bin')
backup = p.with_name(p.name + '.before-lair-wall-test')
b = bytearray(p.read_bytes())
if len(b) != 0xD5DC:
    raise SystemExit('Unexpected secondary size; no changes made.')
u16 = lambda o: struct.unpack_from('>H', b, o)[0]
u32 = lambda o: struct.unpack_from('>I', b, o)[0]
c, v = u32(0x1C), u32(0x10)
if c != 0xBE18 or v + 24 + 16 * 138 > len(b):
    raise SystemExit('Unexpected section layout; no changes made.')
gc, tc = u16(c + 16), u16(c + 20)
if (gc, tc) == (50, 289):
    raise SystemExit('Collision count is already 289; inspect/restore before reapplying.')
if (gc, tc) != (50, 293) or backup.exists():
    raise SystemExit('Unexpected counts or backup already exists; no changes made.')
start = c + 24 + gc * 4
if start + tc * 12 > len(b):
    raise SystemExit('Collision section out of bounds; no changes made.')
targets = {(134,135,136), (136,135,137)}
cells, records, removed = [], [], []
cursor = 0
for i in range(gc):
    first, count = struct.unpack_from('>HH', b, c + 24 + i * 4)
    if first != cursor or first + count > tc:
        raise SystemExit('Unexpected cell indexing; no changes made.')
    cursor += count
    cell_start = len(records)
    for j in range(first, first + count):
        rec = bytes(b[start + j * 12:start + (j + 1) * 12])
        ids = struct.unpack_from('>HHH', rec)
        flags = struct.unpack_from('>I', rec, 8)[0]
        xyz = [struct.unpack_from('>hhh', b, v + 24 + k * 16) for k in ids]
        if ids in targets and flags == 0x81000400 and all(q[2] == -2400 for q in xyz):
            removed.append(j)
        else:
            records.append(rec)
    cells.append((cell_start, len(records) - cell_start))
if cursor != tc or removed != [119,120,153,154]:
    raise SystemExit('Expected four specific wall entries; no changes made.')
for i, pair in enumerate(cells):
    struct.pack_into('>HH', b, c + 24 + i * 4, *pair)
struct.pack_into('>H', b, c + 20, len(records))
b[start:start + tc * 12] = b''.join(records) + bytes(12 * len(removed))
# Preserve the established secondary-effects fix in the candidate as well.
struct.pack_into('>I', b, 0x24, 0)
shutil.copy2(p, backup)
p.write_bytes(b)
print('Lair wall test installed: removed 2 unique triangles / 4 cell entries.')
print('Backup:', backup)
print('No executable rebuild needed. Relaunch using options 1 and 2.')
'@

$reloadTest = @'
from pathlib import Path
from datetime import datetime
import shutil
p = Path('src/recomp_api.cpp')
text = p.read_text(encoding='utf-8')
marker = '// Project A: per-load transplant state.'
if marker in text:
    raise SystemExit('Reload test already installed.')
def change(old, new):
    global text
    if text.count(old) != 1:
        raise SystemExit('Expected one source anchor: ' + old[:90] + '; source left unchanged.')
    text = text.replace(old, new)
change('    static uint32_t bk_secondary_asset = 0;', '''    static uint32_t bk_secondary_asset = 0;
    // Project A: per-load transplant state.
    static bool attempted_bk_sm_injection = false;
    static bool attempted_bk_sm_resb = false;
    static bool bk_primary_loaded = false;
    static bool bk_safe_spawn_applied = false;
    static uint32_t sample_count = 0;
    static uint32_t bk_previous_loaded_map = 0xFFFFFFFFu;
    static unsigned bk_load_serial = 0;
    static float bk_spawn_xyz[3] = {3955.0f, -490.0f, 6484.0f};''')
change('        static uint32_t sample_count = 0;', '')
change('            static bool bk_safe_spawn_applied = false;', '')
change('        static bool attempted_bk_sm_resb = false;', '')
change('            static bool attempted_bk_sm_injection = false;', '')
change('if (map != 0x00AFu || !bk_house_test_active)', 'if (map != 0x00AFu || !bk_house_test_active || !bk_primary_loaded)')
change('bk_house_test_active && !attempted_bk_sm_resb &&', 'bk_house_test_active && bk_primary_loaded && !attempted_bk_sm_resb &&')
change('sx.f =  3955.0f;', 'sx.f = bk_spawn_xyz[0];')
change('sy.f =  -490.0f;', 'sy.f = bk_spawn_xyz[1];')
change('sz.f =  6484.0f;', 'sz.f = bk_spawn_xyz[2];')
change('"with BK spawn=(%.2f, %.2f, %.2f)\\n",', '"with BK spawn=(%.2f, %.2f, %.2f)\\n",')
anchor = '''        // Project A first BK -> BT live transplant.'''
change(anchor, '''        if (id == 106) {
            const uint32_t from_map = bk_previous_loaded_map;
            bk_previous_loaded_map = map;
            ++bk_load_serial;
            attempted_bk_sm_injection = false;
            attempted_bk_sm_resb = false;
            bk_primary_loaded = false;
            bk_secondary_asset = 0;
            bk_safe_spawn_applied = false;
            sample_count = 0;
            if (map == 0x00AFu && from_map == 0x00ADu) {
                // BK setup warp 0x13: external lair arrival.
                bk_spawn_xyz[0] = 0.0f;
                bk_spawn_xyz[1] = 1784.0f;
                bk_spawn_xyz[2] = -3353.0f;
            } else {
                // BK setup warp 0x12: external house arrival.
                bk_spawn_xyz[0] = 3955.0f;
                bk_spawn_xyz[1] = -490.0f;
                bk_spawn_xyz[2] = 6484.0f;
            }
            std::fprintf(stderr,
                "[bkload] #%u from=0x%08X to=0x%04X armed=%u "
                "spawn=(%.2f, %.2f, %.2f)\\n",
                bk_load_serial, from_map, map,
                bk_house_test_active ? 1u : 0u,
                bk_spawn_xyz[0], bk_spawn_xyz[1], bk_spawn_xyz[2]);
            std::fflush(stderr);
        }

''' + anchor)
anchor = '''                            std::fprintf(
                                stderr,
                                "[bkinject] SUCCESS "'''
change(anchor, '''                            bk_primary_loaded = true;

''' + anchor)
backup = p.with_name(p.name + '.before-reload-' + datetime.now().strftime('%Y%m%d-%H%M%S'))
shutil.copy2(p, backup)
p.write_text(text, encoding='utf-8')
print('Per-load injection and lair-return spawn test installed.')
print('Backup:', backup)
print('Build with menu option 6 before launching.')
'@

$modeInstall = @'
from pathlib import Path
from datetime import datetime
import shutil
p = Path('src/recomp_api.cpp')
text = p.read_text(encoding='utf-8')
marker = '// Project A: selectable Spiral Mountain mode.'
if marker in text:
    raise SystemExit('Mode switch already installed.')
def change(old, new):
    global text
    if text.count(old) != 1:
        raise SystemExit('Expected one source anchor: ' + old[:90] + '; source left unchanged.')
    text = text.replace(old, new)
change('    static float bk_spawn_xyz[3] = {3955.0f, -490.0f, 6484.0f};',
'''    static float bk_spawn_xyz[3] = {3955.0f, -490.0f, 6484.0f};
    // Project A: selectable Spiral Mountain mode.
    static bool bk_sm_bt_selected = false;''')
change('            sample_count = 0;',
'''            sample_count = 0;
            bk_sm_bt_selected = false;
            if (map == 0x00AFu) {
                std::FILE* mode_file = std::fopen("project-a-sm.mode", "rb");
                if (mode_file != nullptr) {
                    char mode[16]{};
                    const int fields = std::fscanf(mode_file, "%15s", mode);
                    std::fclose(mode_file);
                    if (fields == 1 && std::strcmp(mode, "BK") == 0) {
                        bk_house_test_active = true;
                    } else {
                        // BT or an invalid setting uses the original assets.
                        bk_sm_bt_selected = true;
                        bk_house_test_active = false;
                        if (fields != 1 || std::strcmp(mode, "BT") != 0) {
                            std::fprintf(stderr,
                                "[bkmode] invalid setting; using BT\\n");
                        }
                    }
                    std::fprintf(stderr,
                        "[bkmode] next SM load uses %s geometry\\n",
                        bk_sm_bt_selected ? "BT" : "BK");
                    std::fflush(stderr);
                }
            }''')
change('            if (!bk_house_test_active) {',
       '            if (!bk_house_test_active && !bk_sm_bt_selected) {')
backup = p.with_name(p.name + '.before-mode-' + datetime.now().strftime('%Y%m%d-%H%M%S'))
shutil.copy2(p, backup)
p.write_text(text, encoding='utf-8')
print('BK/BT geometry mode switch installed. Backup:', backup)
print('Build with option 6. Modes change only on the next Spiral Mountain load.')
'@

Write-Host 'Project A controls: house-exit workflow and diagnostic tests.' -ForegroundColor Cyan
Write-Host 'Launch unarmed, enter Banjo''s house, then arm while inside and exit.'
while ($true) {
    Write-Host ''
    Write-Host '1  Launch fresh game with a timestamped log (game must be closed)'
    Write-Host '2  Arm map transplant (use while INSIDE Banjo''s house)'
    Write-Host '3  Capture blocked position (then return and push against obstruction)'
    Write-Host '4  Capture secondary RAM (existing dump probe)'
    Write-Host '5  Export filtered latest launch log and open output folder'
    Write-Host '6  Build executable (game must be closed)'
    Write-Host '7  Apply targeted lair-wall collision TEST (game must be closed)'
    Write-Host '8  Restore secondary candidate from before lair-wall test'
    Write-Host '9  Show current status'
    Write-Host '10 Install reload/return-spawn TEST (then build with option 6)'
    Write-Host '11 Install BK/BT mode switch (then build with option 6)'
    Write-Host '12 Select BK geometry for NEXT Spiral Mountain load'
    Write-Host '13 Select BT geometry for NEXT Spiral Mountain load (Isle o Hags route)'
    Write-Host '0  Exit menu (leaves the game running)'
    $choice = Read-Host 'Choose a number'
    if ($choice -eq '0') { break }
    try {
        switch ($choice) {
            '1' {
                Assert-GameClosed
                $exe = Join-Path $ProjectRoot 'build-cmake\BanjoTooieRecompiled.exe'
                if (-not (Test-Path -LiteralPath $exe)) { throw "Executable missing: $exe" }
                foreach ($flag in @('project-a-house.arm','project-a-position.arm','project-a-dump.arm')) {
                    if (Test-Path -LiteralPath $flag) { Remove-Item -LiteralPath $flag }
                }
                Set-Content -LiteralPath '.\project-a-sm.mode' -Value 'BT' -Encoding Ascii
                $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
                $script:LastLog = Join-Path $ProjectRoot "project-a-house-exit-$stamp.log"
                $game = Start-Process -FilePath $exe -WorkingDirectory $ProjectRoot `
                    -RedirectStandardError $script:LastLog -PassThru
                Write-Host "Launched PID $($game.Id). Log: $script:LastLog" -ForegroundColor Green
                Write-Host 'Enter the actual house interior, then select 2 and exit the house.'
            }
            '2' {
                Set-Content -LiteralPath '.\project-a-sm.mode' -Value 'BK' -Encoding Ascii
                Arm-Probe 'project-a-house.arm'
            }
            '3' {
                New-Item -Path '.\research\project-a' -ItemType Directory -Force | Out-Null
                Add-Content -Path '.\research\project-a\bk-blocked-positions.txt' `
                    -Value ("--- Capture armed: " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " ---")
                Arm-Probe 'project-a-position.arm'
                Write-Host 'Return to the game and push toward the obstruction. Requires the position probe build.'
            }
            '4' { Arm-Probe 'project-a-dump.arm' }
            '5' {
                $log = Get-LatestLog
                $txt = [IO.Path]::ChangeExtension($log, '.txt')
                Select-String -LiteralPath $log `
                    -Pattern '\[bkarm|\[bkmode|\[bkload|\[mapstage|\[bkinject|\[bksegB|\[bkspawn112|\[playerset112|\[bkramdump|\[bkposition' |
                    ForEach-Object { $_.Line } | Set-Content -LiteralPath $txt -Encoding UTF8
                Write-Host "Filtered log: $txt" -ForegroundColor Green
                Write-Host "Position captures: $ProjectRoot\research\project-a\bk-blocked-positions.txt"
                Start-Process explorer.exe -ArgumentList ('"' + (Join-Path $ProjectRoot 'research\project-a') + '"')
            }
            '6' {
                Assert-GameClosed
                cmake --build .\build-cmake --config Release -j 4
                if ($LASTEXITCODE -ne 0) { throw "Build failed with exit code $LASTEXITCODE." }
                Write-Host 'Build completed.' -ForegroundColor Green
            }
            '7' {
                Assert-GameClosed
                $wallTest | python -
                if ($LASTEXITCODE -ne 0) { throw 'Wall test was not applied; see the message above.' }
            }
            '8' {
                Assert-GameClosed
                $candidate = '.\research\project-a\bt-candidates\14D0.model.btcandidate.bin'
                $backup = $candidate + '.before-lair-wall-test'
                if (-not (Test-Path -LiteralPath $backup)) { throw 'Lair-wall test backup not found.' }
                Copy-Item -LiteralPath $backup -Destination $candidate -Force
                Write-Host 'Restored pre-wall-test secondary candidate. Backup retained.' -ForegroundColor Green
            }
            '9' {
                Write-Host "Project: $ProjectRoot"
                $running = @(Get-Process -Name 'BanjoTooieRecompiled' -ErrorAction SilentlyContinue)
                Write-Host "Running game processes: $($running.Count)"
                foreach ($flag in @('project-a-house.arm','project-a-position.arm','project-a-dump.arm')) {
                    Write-Host "$flag exists: $(Test-Path -LiteralPath $flag)"
                }
                if ($script:LastLog) { Write-Host "This menu's latest launch log: $script:LastLog" }
                Write-Host 'Arm files can disappear after the game consumes them.'
                if (Test-Path -LiteralPath '.\project-a-sm.mode') {
                    Write-Host ('Next SM mode setting: ' + (Get-Content -LiteralPath '.\project-a-sm.mode' -Raw).Trim())
                } else { Write-Host 'No mode setting: legacy arm behavior.' }
            }
            '10' {
                Assert-GameClosed
                $reloadTest | python -
                if ($LASTEXITCODE -ne 0) { throw 'Reload test was not installed; see the message above.' }
            }
            '11' {
                Assert-GameClosed
                $modeInstall | python -
                if ($LASTEXITCODE -ne 0) { throw 'Mode switch was not installed; see the message above.' }
            }
            '12' {
                Set-Content -LiteralPath '.\project-a-sm.mode' -Value 'BK' -Encoding Ascii
                Write-Host 'BK selected for the next SM load. Exit the house or lair to apply.' -ForegroundColor Green
            }
            '13' {
                Set-Content -LiteralPath '.\project-a-sm.mode' -Value 'BT' -Encoding Ascii
                Write-Host 'BT selected for the next SM load. Exit the house or lair to apply.' -ForegroundColor Green
            }
            default { Write-Host 'Choose one of the listed numbers.' }
        }
    } catch { Write-Host $_.Exception.Message -ForegroundColor Red }
}
