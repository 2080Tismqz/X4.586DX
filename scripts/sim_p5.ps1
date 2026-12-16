param([switch]$Stall,[switch]$Extra,[switch]$IPC,[switch]$Post,[switch]$Bench,[string]$Bin='C:/AMDDesignTools/2026.1/Vivado/bin')
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/..").Path
$work=Join-Path $root $(if ($Stall -and $Extra) {'build/sim_stall'} elseif ($Extra) {'build/sim_extra'} elseif ($IPC) {'build/sim_ipc'} elseif ($Bench) {'build/sim_bench'} elseif ($Post) {'build/sim_post'} else {'build/sim_p5'})
New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item "$root/rtl/tetrium/gen/ucode_rom.hex" "$work/ucode_rom.hex" -Force
Push-Location $work
try {
 $svfiles=@("$root/rtl/tetrium/gen/tetrium_pkg.sv") + ((Get-ChildItem "$root/rtl/tetrium/*.sv").FullName)
 $vfiles=foreach($d in 'i8087','periph','video'){
  (Get-ChildItem "$root/rtl/$d/*.v").FullName
 }
 $opts=@('-d','SIMULATION','-d','SIM','-i',"$root/rtl/tetrium",'-i',"$root/rtl/tetrium/gen",'-i',"$root/rtl/i8087")
 if($Stall){$opts+=@('-d','HP_STALL')}
 if($IPC){python "$root/sim/ipc_rom.py"; if($LASTEXITCODE){throw "ROM failed"}; $opts+=@('-d','IPC_TEST')}
 elseif($Extra){python "$root/scripts/benchmark_v25.py" --smoke; if($LASTEXITCODE){throw "ROM failed"}; $opts+=@('-d','BENCH_TEST','-d','EXTRA_TEST')}
 elseif($Bench){python "$root/scripts/run_benchmark_v24_jtag.py" --smoke; if($LASTEXITCODE){throw "ROM failed"}; $opts+=@('-d','BENCH_TEST')}
 elseif(!$Post){python "$root/sim/p5_rom.py"; if($LASTEXITCODE){throw "ROM failed"}; $opts+=@('-d','P5_TEST')}
 & "$Bin/xvlog.bat" --sv @opts @svfiles
 if($LASTEXITCODE){throw 'xvlog sv failed'}
 & "$Bin/xvlog.bat" @opts @vfiles "$root/rtl/soc/l2_cache_axi.v" "$root/rtl/soc/i486_soc_axi.v" "$root/sim/tb_i486_soc.v"
 if($LASTEXITCODE){throw 'xvlog v failed'}
 & "$Bin/xelab.bat" tb_i486_soc -O0 --incr -s soc
 if($LASTEXITCODE){throw 'xelab failed'}
 & "$Bin/xsim.bat" soc -runall
 if($LASTEXITCODE -or !(Select-String -Quiet -Path xsim.log -Pattern '=== ALL .* TESTS PASSED ===') -or (Select-String -Quiet -Path xsim.log -SimpleMatch '[FAIL]')){throw 'simulation failed'}
} finally {Pop-Location}
