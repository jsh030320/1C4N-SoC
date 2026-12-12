// UVM top: soc_top 과 인터페이스 연결, 데이터 로드, Injected Bug 제어, run_test
// +BOOTROM +FLASH (메모리 모델), +FRAMES=<frames.hex> +LABELS=<labels.hex>, +UVM_TESTNAME
// +INJECT_BUG=<0:off, 1:class오염, 2:fid오염, 3:출력고착> +INJECT_TARGET=<n>
`timescale 1ns/1ps
module soc_tb_top;
    import uvm_pkg::*;
    import soc_uvm_pkg::*;
    logic clk = 0, rst_n = 0;
    always #32.5 clk = ~clk;

    cam_if  cam  (clk);
    gpio_if gpio (clk);
    bus_if  bus  (clk);

    logic [11:0] dut_gpio_out;
    logic [11:0] bug_gpio_out  = 12'h000;
    logic [11:0] prev_dut_gpio = 12'h000;
    int          inject_bug    = 0;
    int          inject_target = 2;
    int          gpio_chg_cnt  = 0;

    soc_top dut (
        .clk, .rst_n,
        .cam_vsync(cam.vsync), .cam_valid(cam.valid), .cam_data(cam.data),
        .gpio_out(dut_gpio_out), .gpio_in(gpio.in)
    );

    assign gpio.out     = (inject_bug == 0) ? dut_gpio_out : bug_gpio_out;
    assign bus.dma_wr   = dut.u_sbc.dma_gnt;
    assign bus.dma_addr = dut.u_sbc.dma_addr;
    assign bus.dma_data = dut.u_sbc.dma_wdata;
    assign bus.dma_done = dut.u_dma.evt_dma;
    assign bus.rst_n    = rst_n;

    always @(negedge clk) begin
        if (!rst_n) begin
            prev_dut_gpio <= 12'h000;
            bug_gpio_out  <= 12'h000;
            gpio_chg_cnt  <= 0;
        end else if (inject_bug != 0) begin
            if (inject_bug == 3) begin
                bug_gpio_out <= 12'h000;
            end else if (dut_gpio_out !== prev_dut_gpio) begin
                gpio_chg_cnt  <= gpio_chg_cnt + 1;
                prev_dut_gpio <= dut_gpio_out;
                if ((gpio_chg_cnt + 1) == inject_target) begin
                    if (inject_bug == 1) begin
                        bug_gpio_out <= {
                            dut_gpio_out[11:4],
                            (dut_gpio_out[3:0] == 4'd9) ? 4'd0 : (dut_gpio_out[3:0] + 4'd1)
                        };
                        $display("[INJECT_BUG] mode=1 (class corrupt) out#%0d: %03h -> %03h",
                                 gpio_chg_cnt + 1, dut_gpio_out,
                                 {dut_gpio_out[11:4],
                                  (dut_gpio_out[3:0] == 4'd9) ? 4'd0 : (dut_gpio_out[3:0] + 4'd1)});
                    end else if (inject_bug == 2) begin
                        bug_gpio_out <= {dut_gpio_out[11:4] ^ 8'h80, dut_gpio_out[3:0]};
                        $display("[INJECT_BUG] mode=2 (fid corrupt) out#%0d: %03h -> %03h",
                                 gpio_chg_cnt + 1, dut_gpio_out,
                                 {dut_gpio_out[11:4] ^ 8'h80, dut_gpio_out[3:0]});
                    end else begin
                        bug_gpio_out <= dut_gpio_out;
                    end
                end else begin
                    bug_gpio_out <= dut_gpio_out;
                end
            end
        end
    end

    initial begin
        string wave_f;
if ($value$plusargs("WAVE=%s", wave_f)) begin
    $dumpfile(wave_f);
    $dumpvars(1, soc_tb_top, soc_tb_top.cam, soc_tb_top.gpio, soc_tb_top.bus,
                 soc_tb_top.dut, soc_tb_top.dut.u_dma, soc_tb_top.dut.u_cc, soc_tb_top.dut.u_sbc);
end
        string f;
        void'($value$plusargs("INJECT_BUG=%d", inject_bug));
        void'($value$plusargs("INJECT_TARGET=%d", inject_target));
        if ($value$plusargs("FRAMES=%s", f)) $readmemh(f, g_frames);
        if ($value$plusargs("LABELS=%s", f)) $readmemh(f, g_labels);
        uvm_config_db #(virtual cam_if)::set(null, "*", "cam_vif", cam);
        uvm_config_db #(virtual gpio_if)::set(null, "*", "gpio_vif", gpio);
        uvm_config_db #(virtual bus_if)::set(null, "*", "bus_vif", bus);
        repeat (4) @(negedge clk);
        rst_n = 1;
    end
    initial run_test();
endmodule
