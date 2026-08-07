module mmaccel_axi (
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME aclk, ASSOCIATED_BUSIF s_axi:s_axis:m_axis, ASSOCIATED_RESET aresetn" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
    input  logic        aclk,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME aresetn, POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 aresetn RST" *)
    input  logic        aresetn,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWADDR" *)
    input  logic [5:0]  s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWVALID" *)
    input  logic        s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi AWREADY" *)
    output logic        s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WDATA" *)
    input  logic [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WSTRB" *)
    input  logic [3:0]  s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WVALID" *)
    input  logic        s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi WREADY" *)
    output logic        s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BRESP" *)
    output logic [1:0]  s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BVALID" *)
    output logic        s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi BREADY" *)
    input  logic        s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARADDR" *)
    input  logic [5:0]  s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARVALID" *)
    input  logic        s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi ARREADY" *)
    output logic        s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RDATA" *)
    output logic [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RRESP" *)
    output logic [1:0]  s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RVALID" *)
    output logic        s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 s_axi RREADY" *)
    input  logic        s_axi_rready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TDATA" *)
    input  logic [63:0] s_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TKEEP" *)
    input  logic [7:0]  s_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TVALID" *)
    input  logic        s_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TREADY" *)
    output logic        s_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 s_axis TLAST" *)
    input  logic        s_axis_tlast,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TDATA" *)
    output logic [63:0] m_axis_tdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TKEEP" *)
    output logic [7:0]  m_axis_tkeep,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TVALID" *)
    output logic        m_axis_tvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TREADY" *)
    input  logic        m_axis_tready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 m_axis TLAST" *)
    output logic        m_axis_tlast,
    output logic [2:0]  status_rgb_led
);
  logic [5:0] awaddr;
  logic [31:0] wdata;
  logic aw_hold, w_hold;
  logic start, soft_reset, idle, busy, done, protocol_error;
  logic [63:0] core_cycles;
  logic [3:0] debug_state;
  logic [9:0] debug_input_beat;
  logic [10:0] debug_output_beat;
  logic [2:0] led_override_rgb;
  logic led_override_enable;

  assign s_axi_awready = !aw_hold && !s_axi_bvalid;
  assign s_axi_wready = !w_hold && !s_axi_bvalid;
  assign s_axi_bresp = 2'b00;
  assign s_axi_arready = !s_axi_rvalid;
  assign s_axi_rresp = 2'b00;

  always_ff @(posedge aclk) begin
    if (!aresetn) begin
      aw_hold <= 0;
      w_hold <= 0;
      s_axi_bvalid <= 0;
      s_axi_rvalid <= 0;
      s_axi_rdata <= 0;
      start <= 0;
      soft_reset <= 0;
      led_override_rgb <= 0;
      led_override_enable <= 0;
    end else begin
      start <= 0;
      soft_reset <= 0;
      if (s_axi_awready && s_axi_awvalid) begin
        awaddr <= s_axi_awaddr;
        aw_hold <= 1;
      end
      if (s_axi_wready && s_axi_wvalid) begin
        wdata <= s_axi_wdata;
        w_hold <= 1;
      end
      if (aw_hold && w_hold && !s_axi_bvalid) begin
        if (awaddr[5:2] == 0) begin
          start <= wdata[0];
          soft_reset <= wdata[1];
        end else if (awaddr[5:2] == 4'h6) begin
          led_override_rgb <= wdata[2:0];
          led_override_enable <= wdata[8];
        end
        aw_hold <= 0;
        w_hold <= 0;
        s_axi_bvalid <= 1;
      end
      if (s_axi_bvalid && s_axi_bready)
        s_axi_bvalid <= 0;
      if (s_axi_arready && s_axi_arvalid) begin
        case (s_axi_araddr[5:2])
          4'h0: s_axi_rdata <= 32'h0;
          4'h1: s_axi_rdata <= {28'h0, protocol_error, done, busy, idle};
          4'h2: s_axi_rdata <= core_cycles[31:0];
          4'h3: s_axi_rdata <= core_cycles[63:32];
          4'h4: s_axi_rdata <= 32'h0001_0000;
          4'h5: s_axi_rdata <= {7'h0, debug_output_beat,
                                debug_input_beat, debug_state};
          4'h6: s_axi_rdata <= {23'h0, led_override_enable,
                                5'h0, led_override_rgb};
          default: s_axi_rdata <= 32'h0;
        endcase
        s_axi_rvalid <= 1;
      end
      if (s_axi_rvalid && s_axi_rready)
        s_axi_rvalid <= 0;
    end
  end

  mmaccel_core core (
      .aclk, .aresetn, .start, .soft_reset, .idle, .busy, .done,
      .protocol_error, .core_cycles,
      .debug_state, .debug_input_beat, .debug_output_beat,
      .s_axis_tdata, .s_axis_tkeep, .s_axis_tvalid, .s_axis_tready,
      .s_axis_tlast, .m_axis_tdata, .m_axis_tkeep, .m_axis_tvalid,
      .m_axis_tready, .m_axis_tlast
  );

  mmaccel_status_rgb status_led (
      .aresetn, .idle, .busy, .done, .protocol_error,
      .override_enable(led_override_enable),
      .override_rgb(led_override_rgb), .status_rgb_led
  );
endmodule
