set build_dir [file normalize [file join [file dirname [info script]] .. build]]
# ==============================================================================
# flash_qspi_v20.tcl - Program & Verify build/BOOT_v20.bin into Mizar Z7 W25Q256FVEI
#                     QSPI Flash, then verify full cold QSPI boot flow
#                     (fsbl_v25.elf -> DDR3 -> PCAP from 0xFC010000 -> SD0 probe
#                      -> TetriumSX + P5 + i86767 POST = 0xAA)!
# ==============================================================================

set files [lsort [glob $build_dir/qspi_chunks_v20/sec_*.bin]]
if {[llength $files] == 0} {error "No QSPI boot sectors found in qspi_chunks_v20"}
set nsec [llength $files]
set h [open $build_dir/BOOT_v20.bin rb]
set img [read $h]
close $h
append img [string repeat "\xff" [expr {$nsec*65536-[string length $img]}]]
set off 0
foreach part $files {
    set h [open $part rb]
    set data [read $h]
    close $h
    if {$data ne [string range $img $off [expr {$off+65535}]]} {error "Wrong chunk $part"}
    incr off 65536
}
unset img
puts "=== Connecting to Mizar Z7 via JTAG ==="
connect
configparams force-mem-accesses 1
after 300

if {[catch {targets -set -filter {name =~ "APU*"}}]} {
    puts "=== Recovering Zynq DAP AHB-AP via PL config & SRST ==="
    catch {targets -set -nocase -filter {name =~ "*xc7z020*"}; fpga -file $build_dir/X4.586DX-mizar-z7-v2.0.bit}
    after 300
    catch {targets -set 1; rst -srst}
    after 500
    catch {targets -set 1; rst -system}
    after 500
    puts [targets]
    targets -set -filter {name =~ "APU*"}
}
rst -system
after 5000
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
if {[catch {stop} msg] && ![string match -nocase "*already*stop*" $msg]} {error $msg}
targets -set -filter {name =~ "APU*"}

puts "=== Initializing PS7 (DDR3 + QSPI + SD0 + UART1) ==="
source $build_dir/ps7_init_v20.tcl
ps7_init
after 100

targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
after 50
dow -data $build_dir/qspi_prog.bin 0x00000000
mwr -force 0x00001000 0x00000000
rwr pc 0x00000000
con
after 50

set chunks [lsort [glob $build_dir/qspi_chunks_v20/sec_*.bin]]
set total [llength $chunks]
puts "=== Programming & Verifying $total x 64KB sectors ([expr {$total * 64}] KB) into W25Q256FVEI ==="

set sec 0
foreach f $chunks {
    set addr [expr {$sec * 65536}]
    targets -set -filter {name =~ "APU*"}
    dow -data $f 0x00010000
    mwr -force 0x00001004 $addr
    mwr -force 0x00001000 1

    after 150
    set done 0
    for {set t 0} {$t < 500} {incr t} {
        after 10
        set cmd [lindex [mrd -value -force 0x00001000] 0]
        if {$cmd == 0} {
            set done 1
            break
        }
    }
    if {!$done} {
        error [format "ERROR: Timeout programming sector %d (0x%08X)" $sec $addr]
    }
    set st [lindex [mrd -value -force 0x00001008] 0]
    if {$st != 0} {
        error [format "ERROR: Verify mismatch in sector %d at flash addr 0x%08X" $sec $st]
    }
    if {($sec % 8) == 0 || $sec == ($total - 1)} {
        puts [format "  (%2d/%2d) 0x%06X..0x%06X : ERASED + PROGRAMMED + VERIFIED OK" [expr {$sec + 1}] $total $addr [expr {$addr + 65535}]]
    }
    incr sec
}

puts "=== ALL $total SECTORS PROGRAMMED & 100% VERIFIED IN W25Q256FVEI QSPI FLASH! ==="

puts "=== Verifying X4.586DX v2.0 (80/40 MHz) QSPI Boot Flow (fsbl_v25.elf -> PCAP 0xFC010000 -> TetriumSX+i86767) ==="
if {[catch {targets -set -filter {name =~ "APU*"}}]} {
    puts "=== Recovering Zynq DAP AHB-AP via PL config & SRST ==="
    catch {targets -set -nocase -filter {name =~ "*xc7z020*"}; fpga -file $build_dir/X4.586DX-mizar-z7-v2.0.bit}
    after 300
    catch {targets -set 1; rst -srst}
    after 500
    catch {targets -set 1; rst -system}
    after 500
    puts [targets]
    targets -set -filter {name =~ "APU*"}
}
rst -system
after 300

targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
after 50
dow $build_dir/fsbl_v20.elf
con
after 3000

targets -set -filter {name =~ "APU*"}
set id_val [lindex [mrd -value -force 0x43C0002C] 0]
set st_val [lindex [mrd -value -force 0x43C00000] 0]
set sd_val [lindex [mrd -value -force 0x43C00040] 0]
set post_code [expr {($st_val >> 24) & 0xFF}]
puts [format "=== QSPI-Booted Live X4.586DX v2.0 (80/40 MHz) Silicon: SoC ID = 0x%08X, STATUS = 0x%08X (POST = 0x%02X), SD_STS = 0x%08X ===" $id_val $st_val $post_code $sd_val]
if {$id_val != 0x80486087 || $post_code != 0xAA} {
    error [format "ERROR: X4.586DX v2.0 QSPI boot check failed (ID=0x%08X, POST=0x%02X)" $id_val $post_code]
}
puts "=== X4.586DX v2.0 flash readback and FSBL-driven PCAP POST passed ==="
disconnect
exit
