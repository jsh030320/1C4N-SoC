// 기능 coverage (Verilator covergroup 지원이 제한적이라 직접 센다)
class soc_coverage extends uvm_component;
    `uvm_component_utils(soc_coverage)
    uvm_analysis_imp_out #(gpio_item, soc_coverage) out_imp;
    uvm_analysis_imp_cam #(cam_item, soc_coverage)  cam_imp;
    int cls_hit [10];
    int gap_bin [3];                // 짧음(<1000), 중간(<40000), 김
    int pat_bin [3];                // 0: dataset, 1: noise, 2: corner
    int bubble_cnt = 0;
    function new(string name, uvm_component parent);
        super.new(name, parent);
        out_imp = new("out_imp", this);
        cam_imp = new("cam_imp", this);
    endfunction
    function void write_out(gpio_item t);
        if (t.cls < 10) cls_hit[t.cls]++;
    endfunction
    function void write_cam(cam_item t);
        gap_bin[t.gap < 1000 ? 0 : (t.gap < 40000 ? 1 : 2)]++;
        if (t.img >= 0)       pat_bin[0]++;
        else if (t.img == -1) pat_bin[1]++;
        else                  pat_bin[2]++;
        if (t.bubble_pct > 0) bubble_cnt++;
    endfunction
    function void report_phase(uvm_phase phase);
        int covered = 0;
        string s = "";
        for (int c = 0; c < 10; c++) begin
            if (cls_hit[c] > 0) covered++;
            s = {s, $sformatf(" %0d:%0d", c, cls_hit[c])};
        end
        `uvm_info("COV", $sformatf(
            "classes covered %0d/10 [%s ], gaps short/mid/long %0d/%0d/%0d, pat data/noise/corner %0d/%0d/%0d, bubble %0d",
            covered, s, gap_bin[0], gap_bin[1], gap_bin[2], pat_bin[0], pat_bin[1], pat_bin[2], bubble_cnt), UVM_NONE)
    endfunction
endclass