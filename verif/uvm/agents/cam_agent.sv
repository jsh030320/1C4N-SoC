// 카메라 agent: 프레임(128 묶음 워드)과 프레임 사이 간격을 보낸다
class cam_item extends uvm_sequence_item;
    rand bit [7:0] words [128];
    rand int unsigned gap;            // 이전 프레임 끝에서 vsync 까지 클럭
    int img = -1;                     // >=0: 데이터셋, -1: 무작위 패턴, <=-2: 코너 패턴
    int label = -1;
    int unsigned bubble_pct = 0;      // 픽셀 전송 중 cam_valid=0 버블 삽입 확률 (%)
    int unsigned bubble_max = 3;      // 한 번의 버블 최대 클럭 수
    constraint c_gap { gap inside {[200 : 80000]}; }
    `uvm_object_utils(cam_item)
    function new(string name = "cam_item"); super.new(name); endfunction
    function string convert2string();
        return $sformatf("img %0d label %0d gap %0d bubble %0d%%", img, label, gap, bubble_pct);
    endfunction
endclass

typedef uvm_sequencer #(cam_item) cam_sequencer;

class cam_driver extends uvm_driver #(cam_item);
    `uvm_component_utils(cam_driver)
    virtual cam_if vif;
    uvm_analysis_port #(cam_item) ap;      // 보낸 항목 (간격 coverage 용)
    function new(string name, uvm_component parent); super.new(name, parent); ap = new("ap", this); endfunction
    function void build_phase(uvm_phase phase);
        if (!uvm_config_db #(virtual cam_if)::get(this, "", "cam_vif", vif))
            `uvm_fatal("NOVIF", "cam_vif missing")
    endfunction
    task run_phase(uvm_phase phase);
        int bcyc;
        forever begin
            seq_item_port.get_next_item(req);
            repeat (req.gap) @(negedge vif.clk);
            vif.vsync = 1; @(negedge vif.clk); vif.vsync = 0;
            for (int i = 0; i < 128; i++) begin
                if (req.bubble_pct > 0 && ($urandom_range(99) < req.bubble_pct)) begin
                    bcyc = (req.bubble_max > 1) ? (1 + $urandom_range(req.bubble_max - 1)) : 1;
                    vif.valid = 0;
                    repeat (bcyc) @(negedge vif.clk);
                end
                vif.valid = 1; vif.data = req.words[i]; @(negedge vif.clk);
            end
            vif.valid = 0;
            ap.write(req);
            seq_item_port.item_done();
        end
    endtask
endclass

class cam_monitor extends uvm_monitor;
    `uvm_component_utils(cam_monitor)
    virtual cam_if vif;
    uvm_analysis_port #(cam_item) ap;
    function new(string name, uvm_component parent); super.new(name, parent); ap = new("ap", this); endfunction
    function void build_phase(uvm_phase phase);
        if (!uvm_config_db #(virtual cam_if)::get(this, "", "cam_vif", vif))
            `uvm_fatal("NOVIF", "cam_vif missing")
    endfunction
    task run_phase(uvm_phase phase);
        cam_item it;
        int n, last_end;
        last_end = 0;
        forever begin
            @(posedge vif.clk);
            if (vif.vsync) begin
                it = cam_item::type_id::create("mon");
                it.gap = 0;
                n = 0;
                while (n < 128) begin
                    @(posedge vif.clk);
                    if (vif.vsync) n = 0;
                    else if (vif.valid) begin it.words[n] = vif.data; n++; end
                end
                ap.write(it);
            end
        end
    endtask
endclass

class cam_agent extends uvm_agent;
    `uvm_component_utils(cam_agent)
    cam_sequencer sqr;
    cam_driver    drv;
    cam_monitor   mon;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        sqr = cam_sequencer::type_id::create("sqr", this);
        drv = cam_driver::type_id::create("drv", this);
        mon = cam_monitor::type_id::create("mon", this);
    endfunction
    function void connect_phase(uvm_phase phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass
