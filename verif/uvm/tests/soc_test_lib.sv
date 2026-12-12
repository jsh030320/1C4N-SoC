// 시험들. 공통: 부팅을 기다린 뒤 sequence 실행, 마지막 프레임 처리 시간만큼 더 기다림
class soc_base_test extends uvm_test;
    `uvm_component_utils(soc_base_test)
    soc_env env;
    int n_frames = 8;
    int unsigned gap_min = 45000, gap_max = 60000;
    int noise_pct = 0;
    int short_pct = 0;
    int drain = 120000;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        env = soc_env::type_id::create("env", this);
    endfunction
    virtual task stimulus(uvm_phase phase);
        soc_frame_seq seq = soc_frame_seq::type_id::create("seq");
        seq.n = n_frames; seq.gap_min = gap_min; seq.gap_max = gap_max; seq.noise_pct = noise_pct; seq.short_pct = short_pct;
        seq.start(env.cam.sqr);
    endtask
    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        env.gpio.set_run(1);
        #(25000 * 65ns);                // 부팅 (POST + 복사)
        stimulus(phase);
        #(drain * 65ns);
        phase.drop_objection(this);
    endtask
endclass

// 무작위 간격(짧은 간격 포함)과 무작위 패턴: DMA OVF, Host 버림이 섞인다
class soc_stress_test extends soc_base_test;
    `uvm_component_utils(soc_stress_test)
    function new(string name, uvm_component parent);
        super.new(name, parent);
        n_frames = 20; gap_min = 1000; gap_max = 50000; noise_pct = 20; short_pct = 30;
    endfunction
endclass

// RUN 스위치: 꺼진 동안 들어온 프레임은 하나만 대기하고 나머지는 버린다
class soc_run_test extends soc_base_test;
    `uvm_component_utils(soc_run_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task stimulus(uvm_phase phase);
        soc_frame_seq seq = soc_frame_seq::type_id::create("seq");
        env.gpio.set_run(0);
        seq.n = 3; seq.gap_min = 5000; seq.gap_max = 8000;
        seq.start(env.cam.sqr);
        #(20000 * 65ns);
        env.gpio.set_run(1);
        seq = soc_frame_seq::type_id::create("seq2");
        seq.n = 3;
        seq.start(env.cam.sqr);
    endtask
endclass

// 코너 패턴 검증: 극단적 이진 입력 8종 전원 일치 확인
class soc_corner_test extends soc_base_test;
    `uvm_component_utils(soc_corner_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task stimulus(uvm_phase phase);
        soc_corner_seq seq = soc_corner_seq::type_id::create("cseq");
        seq.bubble_pct = 10;
        seq.start(env.cam.sqr);
    endtask
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (env.sb.n_match != 8)
            `uvm_error("CORNER", $sformatf("expected 8 corner matches, got %0d", env.sb.n_match))
    endfunction
endclass

// 전 클래스(0~9) 커버리지 + cam_valid 버블 검증
class soc_all_class_test extends soc_base_test;
    `uvm_component_utils(soc_all_class_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task stimulus(uvm_phase phase);
        soc_all_class_seq seq = soc_all_class_seq::type_id::create("acseq");
        seq.start(env.cam.sqr);
    endtask
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (env.sb.n_match != 10)
            `uvm_error("ALLCLS", $sformatf("expected 10 class matches, got %0d", env.sb.n_match))
    endfunction
endclass

// 폭주(DMA OVF / Host DROP) 발생 후 정상 복구 검증
class soc_ovf_recovery_test extends soc_base_test;
    `uvm_component_utils(soc_ovf_recovery_test)
    int acc_b = 0, out_b = 0, match_b = 0, dropped_b = 0;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task stimulus(uvm_phase phase);
        soc_burst_ovf_seq bseq = soc_burst_ovf_seq::type_id::create("bseq");
        soc_frame_seq     rseq = soc_frame_seq::type_id::create("rseq");
        // Phase 1: 폭주 투입으로 OVF / 프레임 드롭 유도
        bseq.n = 12;
        bseq.start(env.cam.sqr);
        #(90000 * 65ns);                // 폭주 중 받아들여진 1~2프레임 완전 배출 대기
        dropped_b = env.sb.n_cam - env.sb.n_acc;
        acc_b     = env.sb.n_acc;
        out_b     = env.sb.n_out;
        match_b   = env.sb.n_match;
        `uvm_info("OVF_REC", $sformatf("after burst: cam=%0d acc=%0d dropped=%0d out=%0d",
                                       env.sb.n_cam, acc_b, dropped_b, out_b), UVM_LOW)
        if (dropped_b <= 0)
            `uvm_error("OVF_REC", "burst did not trigger any OVF/frame drop")
        // Phase 2: 정상 간격 4프레임 투입 -> 4/4 무손실 복구 확인
        rseq.n = 4; rseq.gap_min = 45000; rseq.gap_max = 52000;
        rseq.start(env.cam.sqr);
    endtask
    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if ((env.sb.n_acc - acc_b) != 4 || (env.sb.n_match - match_b) != 4)
            `uvm_error("OVF_REC", $sformatf("recovery failed: post-burst acc=%0d match=%0d (expected 4/4)",
                                            env.sb.n_acc - acc_b, env.sb.n_match - match_b))
        else
            `uvm_info("OVF_REC", $sformatf("PASS recovery: dropped=%0d during burst, 4/4 recovered cleanly",
                                           dropped_b), UVM_NONE)
    endfunction
endclass

// 랜덤 복합 스트레스: 랜덤 간격 + 노이즈 + cam_valid 버블 + 처리 중 RUN 스위치 비동기 토글
class soc_rand_mix_test extends soc_base_test;
    `uvm_component_utils(soc_rand_mix_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task stimulus(uvm_phase phase);
        soc_frame_seq seq = soc_frame_seq::type_id::create("rseq");
        seq.n = 12; seq.gap_min = 8000; seq.gap_max = 50000;
        seq.noise_pct = 30; seq.short_pct = 20;
        seq.bubble_pct = 25; seq.bubble_max = 4;
        fork
            seq.start(env.cam.sqr);
            begin
                for (int k = 0; k < 4; k++) begin
                    #((8000 + $urandom_range(17000)) * 65ns);
                    env.gpio.set_run(0);
                    #((5000 + $urandom_range(15000)) * 65ns);
                    env.gpio.set_run(1);
                end
            end
        join
        env.gpio.set_run(1);
    endtask
endclass

// Scoreboard 에러 검출 검증용 (+INJECT_BUG=1/2/3 과 함께 실행)
class soc_bug_check_test extends soc_base_test;
    `uvm_component_utils(soc_bug_check_test)
    function new(string name, uvm_component parent);
        super.new(name, parent);
        n_frames = 4; gap_min = 45000; gap_max = 50000;
    endfunction
endclass