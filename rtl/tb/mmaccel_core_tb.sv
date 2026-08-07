`timescale 1ns/1ps

module mmaccel_core_tb;
  logic clk = 0;
  logic resetn = 0;
  logic start = 0;
  logic soft_reset = 0;
  logic idle, busy, done, error;
  logic [63:0] cycles;
  logic [3:0] debug_state;
  logic [9:0] debug_input_beat;
  logic [10:0] debug_output_beat;
  logic [63:0] in_data;
  logic [7:0] in_keep;
  logic in_valid, in_ready, in_last;
  logic [63:0] out_data;
  logic [7:0] out_keep;
  logic out_valid, out_ready, out_last;
  byte signed a [0:4095];
  byte signed b [0:4095];
  integer signed expected;
  integer beat, lane, index;
  integer watchdog;

  always #5 clk = ~clk;

  mmaccel_core dut(
      .aclk(clk), .aresetn(resetn), .start, .soft_reset,
      .idle, .busy, .done, .protocol_error(error), .core_cycles(cycles),
      .debug_state, .debug_input_beat, .debug_output_beat,
      .s_axis_tdata(in_data), .s_axis_tkeep(in_keep),
      .s_axis_tvalid(in_valid), .s_axis_tready(in_ready), .s_axis_tlast(in_last),
      .m_axis_tdata(out_data), .m_axis_tkeep(out_keep),
      .m_axis_tvalid(out_valid), .m_axis_tready(out_ready), .m_axis_tlast(out_last));

  initial begin
    in_valid = 0;
    in_last = 0;
    in_keep = 8'hff;
    out_ready = 0;
    for (index = 0; index < 4096; index = index + 1) begin
      a[index] = ((index / 64) == (index % 64)) ? 1 : 0;
      b[index] = $signed((index * 17 + 3) % 127) - 63;
    end
    repeat (4) @(posedge clk);
    @(negedge clk);
    resetn = 1;
    @(negedge clk);
    start = 1;
    @(posedge clk);
    @(negedge clk);
    start = 0;

    for (beat = 0; beat < 1024; beat = beat + 1) begin
      while (!in_ready) @(negedge clk);
      for (lane = 0; lane < 8; lane = lane + 1) begin
        if (beat < 512)
          in_data[lane*8 +: 8] = a[beat*8+lane];
        else
          in_data[lane*8 +: 8] = b[(beat-512)*8+lane];
      end
      in_last = (beat == 1023);
      in_valid = 1;
      @(posedge clk);
      @(negedge clk);
      in_valid = 0;
      in_last = 0;
    end

    beat = 0;
    watchdog = 0;
    while (!done) begin
      @(negedge clk);
      out_ready = ((watchdog % 7) != 3);
      if (out_valid && out_ready) begin
        for (lane = 0; lane < 2; lane = lane + 1) begin
          index = beat*2+lane;
          expected = b[index];
          if ($signed(out_data[lane*32 +: 32]) !== expected) begin
            $display("FAIL index=%0d got=%0d expected=%0d", index,
                     $signed(out_data[lane*32 +: 32]), expected);
            $fatal(1);
          end
        end
        if (out_last !== (beat == 2047))
          $fatal(1, "TLAST mismatch at beat %0d", beat);
        beat = beat + 1;
      end
      @(posedge clk);
      watchdog = watchdog + 1;
      if (watchdog > 100000)
        $fatal(1, "simulation timeout beats=%0d state=%0d", beat, dut.state);
    end
    if (error || beat != 2048 || cycles == 0)
      $fatal(1, "bad terminal state error=%0d beats=%0d cycles=%0d", error, beat, cycles);
    $display("PASS mmaccel_core identity beats=%0d cycles=%0d", beat, cycles);
    $finish;
  end
endmodule
