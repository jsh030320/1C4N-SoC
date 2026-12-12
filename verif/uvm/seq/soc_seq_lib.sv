// 프레임 sequence: 데이터셋 이미지 또는 무작위 패턴, 간격은 제약 범위 안에서 무작위
class soc_frame_seq extends uvm_sequence #(cam_item);
    `uvm_object_utils(soc_frame_seq)
    int n = 4;
    int unsigned gap_min = 45000, gap_max = 60000;
    int noise_pct = 0;                // 무작위 패턴 프레임 비율 (%)
    int short_pct = 0;                // 짧은 간격(200-1000) 비율 (%), DMA OVF 를 노림
    int unsigned bubble_pct = 0;      // cam_valid 버블 비율 (%)
    int unsigned bubble_max = 3;
    function new(string name = "soc_frame_seq"); super.new(name); endfunction
    task body();
        cam_item it;
        for (int i = 0; i < n; i++) begin
            it = cam_item::type_id::create($sformatf("frame%0d", i));
            start_item(it);
            if ($urandom_range(99) < short_pct) begin
                if (!it.randomize() with { gap inside {[200 : 1000]}; })
                    `uvm_fatal("SEQ", "randomize failed")
            end else if (!it.randomize() with { gap inside {[gap_min : gap_max]}; })
                `uvm_fatal("SEQ", "randomize failed")
            it.bubble_pct = bubble_pct;
            it.bubble_max = bubble_max;
            if ($urandom_range(99) >= noise_pct) begin
                it.img   = $urandom_range(N_IMG_DATA - 1);
                it.label = g_labels[it.img];
                for (int w = 0; w < 128; w++) it.words[w] = g_frames[it.img * 128 + w];
            end
            `uvm_info("SEQ", it.convert2string(), UVM_MEDIUM)
            finish_item(it);
        end
    endtask
endclass

// 코너 패턴 sequence: 극단적 이진 패턴 8종 (RTL과 정수 기준 모델 일치 검증)
class soc_corner_seq extends uvm_sequence #(cam_item);
    `uvm_object_utils(soc_corner_seq)
    int unsigned gap_min = 45000, gap_max = 52000;
    int unsigned bubble_pct = 0;
    function new(string name = "soc_corner_seq"); super.new(name); endfunction

    function void fill_pattern(int p, output bit [7:0] words [128]);
        int row, col;
        for (int w = 0; w < 128; w++) begin
            row = w / 4;
            col = w % 4;
            case (p)
                0: words[w] = 8'hFF;                             // All-1
                1: words[w] = 8'h00;                             // All-0
                2: words[w] = row[0] ? 8'h55 : 8'hAA;            // 1px 체커보드
                3: words[w] = row[0] ? 8'h00 : 8'hFF;            // 가로 줄무늬
                4: words[w] = 8'hAA;                             // 세로 줄무늬
                5: words[w] = (row == 0 || row == 31) ? 8'hFF :
                              (col == 0) ? 8'h80 :
                              (col == 3) ? 8'h01 : 8'h00;        // 외곽 테두리
                6: words[w] = (row >= 12 && row <= 19 && (col == 1 || col == 2))
                              ? 8'hFF : 8'h00;                   // 중앙 블록
                default: words[w] = (w == 0) ? 8'h80 :
                                    (w == 127) ? 8'h01 : 8'h00;  // 양 끝 단일 픽셀
            endcase
        end
    endfunction

    task body();
        int order[8] = '{0, 1, 2, 3, 4, 5, 6, 7};
        bit [7:0] tmp [128];
        int sw;
        cam_item it;

        // 첫 프레임(fid=0) 예측이 0이면 GPIO_OUT=12'h000 변화 미감지 방지
        fill_pattern(order[0], tmp);
        if (soc_ref_model::predict(tmp) == 0) begin
            for (int k = 1; k < 8; k++) begin
                fill_pattern(order[k], tmp);
                if (soc_ref_model::predict(tmp) != 0) begin
                    sw = order[0]; order[0] = order[k]; order[k] = sw;
                    break;
                end
            end
        end

        for (int i = 0; i < 8; i++) begin
            it = cam_item::type_id::create($sformatf("corner%0d", i));
            start_item(it);
            if (!it.randomize() with { gap inside {[gap_min : gap_max]}; })
                `uvm_fatal("SEQ", "randomize failed")
            it.img        = -2 - order[i];
            it.label      = -1;
            it.bubble_pct = bubble_pct;
            fill_pattern(order[i], it.words);
            `uvm_info("SEQ", it.convert2string(), UVM_MEDIUM)
            finish_item(it);
        end
    endtask
endclass

// 전 클래스(0~9) 커버리지 보장 sequence: 예측 클래스 기준 0~9 각 1장 선별 후 셔플
class soc_all_class_seq extends uvm_sequence #(cam_item);
    `uvm_object_utils(soc_all_class_seq)
    int unsigned gap_min = 45000, gap_max = 52000;
    int unsigned bubble_pct = 15;
    function new(string name = "soc_all_class_seq"); super.new(name); endfunction

    task body();
        int picks[10];
        bit [7:0] tmp [128];
        int start, idx, j, sw;
        cam_item it;

        start = $urandom_range(N_IMG_DATA - 1);
        for (int c = 0; c < 10; c++) begin
            picks[c] = -1;
            for (int k = 0; k < N_IMG_DATA; k++) begin
                idx = (start + k) % N_IMG_DATA;
                for (int w = 0; w < 128; w++) tmp[w] = g_frames[idx * 128 + w];
                if (soc_ref_model::predict(tmp) == c) begin
                    picks[c] = idx;
                    break;
                end
            end
            if (picks[c] < 0) picks[c] = c % N_IMG_DATA;
        end

        // Fisher-Yates 셔플
        for (int i = 9; i > 0; i--) begin
            j = $urandom_range(i);
            sw = picks[i]; picks[i] = picks[j]; picks[j] = sw;
        end

        // 첫 프레임(fid=0)은 예측 클래스 0 회피
        for (int w = 0; w < 128; w++) tmp[w] = g_frames[picks[0] * 128 + w];
        if (soc_ref_model::predict(tmp) == 0) begin
            sw = picks[0]; picks[0] = picks[1]; picks[1] = sw;
        end

        for (int i = 0; i < 10; i++) begin
            it = cam_item::type_id::create($sformatf("cls_frame%0d", i));
            start_item(it);
            if (!it.randomize() with { gap inside {[gap_min : gap_max]}; })
                `uvm_fatal("SEQ", "randomize failed")
            it.img        = picks[i];
            it.label      = g_labels[it.img];
            it.bubble_pct = bubble_pct;
            for (int w = 0; w < 128; w++) it.words[w] = g_frames[it.img * 128 + w];
            `uvm_info("SEQ", it.convert2string(), UVM_MEDIUM)
            finish_item(it);
        end
    endtask
endclass

// 폭주(OVF/DROP 유도) sequence: 200~400 클럭 초단기 간격으로 연속 투입
class soc_burst_ovf_seq extends uvm_sequence #(cam_item);
    `uvm_object_utils(soc_burst_ovf_seq)
    int n = 12;
    int noise_pct = 25;
    function new(string name = "soc_burst_ovf_seq"); super.new(name); endfunction
    task body();
        cam_item it;
        for (int i = 0; i < n; i++) begin
            it = cam_item::type_id::create($sformatf("burst%0d", i));
            start_item(it);
            if (!it.randomize() with { gap inside {[200 : 400]}; })
                `uvm_fatal("SEQ", "randomize failed")
            if ($urandom_range(99) >= noise_pct) begin
                it.img   = $urandom_range(N_IMG_DATA - 1);
                it.label = g_labels[it.img];
                for (int w = 0; w < 128; w++) it.words[w] = g_frames[it.img * 128 + w];
            end
            `uvm_info("SEQ", it.convert2string(), UVM_MEDIUM)
            finish_item(it);
        end
    endtask
endclass
