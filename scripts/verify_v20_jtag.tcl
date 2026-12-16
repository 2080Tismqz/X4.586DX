set build_dir [file normalize [file join [file dirname [info script]] .. build]]
connect
configparams force-mem-accesses 1
targets -set -nocase -filter {name =~ "*APU*"}
rst -system
after 500
targets -set -nocase -filter {name =~ "*ARM*#0"}
catch {stop}
targets -set -nocase -filter {name =~ "*APU*"}

source $build_dir/ps7_init_v20.tcl
ps7_init
after 200

# Verify DDR3 0x05000000..0x0FFFFFFC
targets -set -nocase -filter {name =~ "*APU*"}
mwr -force 0x05000000 0x12345678
mwr -force 0x08000000 0xDEADBEEF
mwr -force 0x0FFFFFFC 0x48608087
set d0 [lindex [mrd -force 0x05000000] 1]
set d1 [lindex [mrd -force 0x08000000] 1]
set d2 [lindex [mrd -force 0x0FFFFFFC] 1]
puts "DDR3 @80MHz: 0x05000000=0x$d0  0x08000000=0x$d1  0x0FFFFFFC=0x$d2"

if {![string equal -nocase $d0 12345678] || ![string equal -nocase $d1 DEADBEEF] ||
    ![string equal -nocase $d2 48608087]} {error "DDR3 readback mismatch"}

# Program X4.586DX v2.0 (80 MHz TetriumSX + P5 + 40 MHz i86767) bitstream
fpga -file $build_dir/X4.586DX-mizar-z7-v2.0.bit
after 200
ps7_post_config
after 300

targets -set -nocase -filter {name =~ "*ARM*#0"}
catch {stop}
targets -set -nocase -filter {name =~ "*APU*"}

puts "FCLK0 control: [mrd -force 0xF8000170]"
set soc_id [lindex [mrd -force 0x43C0002C] 1]
puts "SoC ID = 0x$soc_id"
if {![string equal -nocase $soc_id 80486087]} {error "Unexpected SoC ID"}

# Soft-reset CPU and capture full POST + test 'r\r' UART RX
mwr -force 0x43C0000C 1
after 20
mwr -force 0x43C0000C 4
mwr -force 0x43C0000C 0

proc drain_rx {} {
    set out ""
    for {set i 0} {$i < 1024} {incr i} {
        set s [lindex [mrd -value -force 0x43C00000] 0]
        if {($s & 0x1) == 0} break
        set v [expr {[lindex [mrd -value -force 0x43C00004] 0] & 0xFF}]
        append out [format "%c" $v]
    }
    return $out
}

set boot_out ""
for {set w 0} {$w < 60} {incr w} {
    after 30
    append boot_out [drain_rx]
    if {[string first "8086>" $boot_out] >= 0} break
}
puts "POST STATUS = 0x[lindex [mrd -force 0x43C00000] 1]"
puts "=== LIVE 80 MHz X4.586DX v2.0 POST OUTPUT ==="
puts $boot_out
if {[expr {[lindex [mrd -value -force 0x43C00000] 0] >> 24 & 255}] != 170 ||
    [string first {[FAIL]} $boot_out] >= 0 || [regexp -all {\[PASS\]} $boot_out] < 8} {
    error "Hardware POST failed"
}
puts "=== TEST UART RX: SEND 'r\\r' ==="
mwr -force 0x43C00008 114
mwr -force 0x43C00008 13
after 150
puts [drain_rx]
disconnect
exit
