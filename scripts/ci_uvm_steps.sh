# ci_uvm.sh 가 source 한다. UVM 시험.
run_uvm() {  # run_uvm <test> [wave_flag]
  local t=$1 wopt=""
  if [ "${2:-0}" = "1" ]; then wopt="+WAVE=build/logs/wave_${t}.vcd"; fi
  if build/uvm/soc/Vsoc_tb_top +UVM_TESTNAME=$t $wopt +BOOTROM=build/uvm/boot.hex +FLASH=build/uvm/flash.hex \
       +FRAMES=build/uvm/frames.hex +LABELS=build/uvm/labels.hex > build/logs/uvm_$t.log 2>&1 \
     && grep -q "UVM_ERROR :    0" build/logs/uvm_$t.log && grep -q "UVM_FATAL :    0" build/logs/uvm_$t.log; then
    echo "PASS uvm $t: $(grep -o 'camera frames.*' build/logs/uvm_$t.log | head -1)"
    grep -o 'classes covered.*' build/logs/uvm_$t.log | head -1
  else
    echo "FAIL uvm $t"; grep -E "UVM_(ERROR|FATAL)|%Error|Assertion" build/logs/uvm_$t.log | head -30
    tail -n 30 build/logs/uvm_$t.log; fail=1
  fi
}

run_uvm_bug() {  # run_uvm_bug <mode> <expected_err_cnt> <label> [wave_flag]
  local mode=$1 exp=$2 lbl=$3 wopt=""
  local log="build/logs/uvm_bug_${lbl}.log"
  if [ "${4:-0}" = "1" ]; then wopt="+WAVE=build/logs/wave_bug_${lbl}.vcd"; fi
  build/uvm/soc/Vsoc_tb_top +UVM_TESTNAME=soc_bug_check_test +INJECT_BUG=$mode +INJECT_TARGET=2 $wopt \
    +BOOTROM=build/uvm/boot.hex +FLASH=build/uvm/flash.hex \
    +FRAMES=build/uvm/frames.hex +LABELS=build/uvm/labels.hex > "$log" 2>&1 || true
  if grep -Eq "UVM_ERROR :[[:space:]]+${exp}([[:space:]]|$)" "$log" && grep -q "UVM_FATAL :    0" "$log"; then
    echo "PASS uvm bug_${lbl} (caught ${exp} expected UVM_ERROR)"
    grep -E "\[INJECT_BUG\]|UVM_ERROR.*\[SB\]" "$log" | head -6
  else
    echo "FAIL uvm bug_${lbl} (expected ${exp} UVM_ERROR)"
    tail -n 30 "$log"; fail=1
  fi
}

python3 verif/uvm/gen_uvm_data.py > build/logs/uvm_data.log 2>&1 || { echo "FAIL uvm data"; fail=1; }
PKG="board/pkg/soc_pkg.sv"
CPU="chip/top/top_pkg.sv chip/rtl/cpu_pkg.sv chip/pnrSrc/etri050_std.v chip/rtl/ADDER.sv chip/rtl/MUL.sv chip/rtl/ALU_CORE.sv chip/rtl/REGFILE_banked.sv chip/rtl/CPU_CONTROL.sv chip/rtl/CORE.sv chip/rtl/top_cpu_synth.sv"
BRD="board/mem/sram_async.sv board/mem/flash.sv board/mem/boot_rom.sv board/bus/shared_arb.sv board/bus/sys_bus_ctrl.sv board/periph/intc.sv board/periph/gpio.sv board/periph/video_dma.sv board/periph/cluster_ctrl.sv board/worker/worker_node.sv board/host/host_block.sv board/soc_top.sv"
SVA="verif/sva/cpu_sva.sv verif/sva/sbc_sva.sv verif/sva/intc_sva.sv verif/sva/dma_sva.sv verif/sva/cc_sva.sv verif/sva/sva_bind.sv"
if verilator --trace --trace-depth 3 -Wno-fatal -Wno-lint -Wno-style --binary --timing --assert -j "$(nproc)" --timescale 1ns/1ps \
     --top-module soc_tb_top +incdir+"$UVM_HOME" +incdir+verif/uvm +incdir+build/uvm +define+UVM_NO_DPI \
     "$UVM_HOME/uvm_pkg.sv" $PKG $CPU $BRD $SVA verif/uvm/soc_if.sv verif/uvm/soc_uvm_pkg.sv verif/uvm/soc_tb_top.sv \
     --Mdir build/uvm/soc > build/logs/uvm_build.log 2>&1; then
  echo "PASS uvm build"
  run_uvm soc_base_test
  run_uvm soc_stress_test
  run_uvm soc_run_test
  run_uvm soc_corner_test 1
  run_uvm soc_all_class_test
  run_uvm soc_ovf_recovery_test 1
  run_uvm soc_rand_mix_test
  run_uvm_bug 1 1 class_corrupt 1
  run_uvm_bug 2 1 fid_corrupt
  run_uvm_bug 3 2 output_stuck
else
  echo "FAIL uvm build"; grep -E "%Error" build/logs/uvm_build.log | head -40; fail=1
fi
