module mmaccel_core (
    input  logic        aclk,
    input  logic        aresetn,
    input  logic        start,
    input  logic        soft_reset,
    output logic        idle,
    output logic        busy,
    output logic        done,
    output logic        protocol_error,
    output logic [63:0] core_cycles,
    output logic [3:0]  debug_state,
    output logic [9:0]  debug_input_beat,
    output logic [10:0] debug_output_beat,

    input  logic [63:0] s_axis_tdata,
    input  logic [7:0]  s_axis_tkeep,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,
    input  logic        s_axis_tlast,

    output logic [63:0] m_axis_tdata,
    output logic [7:0]  m_axis_tkeep,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,
    output logic        m_axis_tlast
);
  localparam int N = 64;
  localparam int LANES = 8;
  localparam int MATRIX_WORDS = (N*N)/LANES;
  localparam int INPUT_BEATS = MATRIX_WORDS*2;
  localparam int OUTPUT_BEATS = (N*N)/2;

  typedef enum logic [3:0] {
    IDLE, LOAD, CLEAR, FETCH, COMPUTE, STORE,
    DRAIN_FETCH, DRAIN_SEND, COMPLETE
  } state_t;
  state_t state;

  // Packing the matrices into stream-width words gives each memory one read
  // and one write port, allowing Vivado to infer BRAM instead of registers.
  (* ram_style = "block" *) logic [63:0] a_words [0:MATRIX_WORDS-1];
  (* ram_style = "block" *) logic [63:0] b_words [0:MATRIX_WORDS-1];
  (* ram_style = "block" *) logic [63:0] c_words [0:OUTPUT_BEATS-1];

  logic [63:0] a_word_q, b_word_q, output_data;
  logic signed [31:0] accum [0:LANES-1];
  logic [9:0] input_beat;
  logic [10:0] output_beat;
  logic [5:0] row_index, tile_col, k_index;
  logic [1:0] store_pair;
  integer lane;
  integer a_word_index;
  integer b_word_index;
  integer c_word_index;

  assign idle = state == IDLE;
  assign busy = state != IDLE && state != COMPLETE;
  assign done = state == COMPLETE;
  assign s_axis_tready = state == LOAD;
  assign m_axis_tvalid = state == DRAIN_SEND;
  assign m_axis_tkeep = 8'hff;
  assign m_axis_tlast = (state == DRAIN_SEND) &&
                        (output_beat == OUTPUT_BEATS-1);
  assign m_axis_tdata = output_data;
  assign debug_state = state;
  assign debug_input_beat = input_beat;
  assign debug_output_beat = output_beat;

  always_ff @(posedge aclk) begin
    if (!aresetn || soft_reset) begin
      state <= IDLE;
      input_beat <= 0;
      output_beat <= 0;
      row_index <= 0;
      tile_col <= 0;
      k_index <= 0;
      store_pair <= 0;
      protocol_error <= 0;
      core_cycles <= 0;
    end else begin
      if (state != IDLE && state != LOAD && state != COMPLETE)
        core_cycles <= core_cycles + 1;

      case (state)
        IDLE: begin
          if (start) begin
            input_beat <= 0;
            protocol_error <= 0;
            core_cycles <= 0;
            state <= LOAD;
          end
        end

        LOAD: begin
          if (s_axis_tvalid && s_axis_tready) begin
            if (s_axis_tkeep != 8'hff)
              protocol_error <= 1;
            if (input_beat < MATRIX_WORDS)
              a_words[input_beat] <= s_axis_tdata;
            else
              b_words[input_beat-MATRIX_WORDS] <= s_axis_tdata;
            if (s_axis_tlast != (input_beat == INPUT_BEATS-1))
              protocol_error <= 1;
            if (input_beat == INPUT_BEATS-1) begin
              row_index <= 0;
              tile_col <= 0;
              state <= CLEAR;
            end else begin
              input_beat <= input_beat + 1;
            end
          end
        end

        CLEAR: begin
          for (lane = 0; lane < LANES; lane = lane + 1)
            accum[lane] <= 0;
          k_index <= 0;
          state <= FETCH;
        end

        FETCH: begin
          a_word_index = row_index*8 + k_index/8;
          b_word_index = k_index*8 + tile_col/8;
          a_word_q <= a_words[a_word_index];
          b_word_q <= b_words[b_word_index];
          state <= COMPUTE;
        end

        COMPUTE: begin
          for (lane = 0; lane < LANES; lane = lane + 1)
            accum[lane] <= accum[lane] +
                $signed(a_word_q[k_index[2:0]*8 +: 8]) *
                $signed(b_word_q[lane*8 +: 8]);
          if (k_index == N-1) begin
            store_pair <= 0;
            state <= STORE;
          end else begin
            k_index <= k_index + 1;
            state <= FETCH;
          end
        end

        STORE: begin
          c_word_index = row_index*32 + tile_col/2 + store_pair;
          c_words[c_word_index] <= {
              accum[store_pair*2+1], accum[store_pair*2]
          };
          if (store_pair == 3) begin
            if (tile_col == N-LANES) begin
              tile_col <= 0;
              if (row_index == N-1) begin
                output_beat <= 0;
                state <= DRAIN_FETCH;
              end else begin
                row_index <= row_index + 1;
                state <= CLEAR;
              end
            end else begin
              tile_col <= tile_col + LANES;
              state <= CLEAR;
            end
          end else begin
            store_pair <= store_pair + 1;
          end
        end

        DRAIN_FETCH: begin
          output_data <= c_words[output_beat];
          state <= DRAIN_SEND;
        end

        DRAIN_SEND: begin
          if (m_axis_tready) begin
            if (output_beat == OUTPUT_BEATS-1)
              state <= COMPLETE;
            else begin
              output_beat <= output_beat + 1;
              state <= DRAIN_FETCH;
            end
          end
        end

        COMPLETE: begin
          if (start)
            state <= IDLE;
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule
