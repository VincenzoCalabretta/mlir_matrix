module mmaccel_status_rgb (
    input  logic       aresetn,
    input  logic       idle,
    input  logic       busy,
    input  logic       done,
    input  logic       protocol_error,
    input  logic       override_enable,
    input  logic [2:0] override_rgb,
    output logic [2:0] status_rgb_led
);
  // Bit order is {blue, green, red}; the ZUBoard LED drivers are active-high.
  localparam logic [2:0] OFF    = 3'b000;
  localparam logic [2:0] RED    = 3'b001;
  localparam logic [2:0] GREEN  = 3'b010;
  localparam logic [2:0] YELLOW = 3'b011;
  localparam logic [2:0] BLUE   = 3'b100;

  always_comb begin
    if (!aresetn)
      status_rgb_led = OFF;
    else if (override_enable)
      status_rgb_led = override_rgb;
    else if (protocol_error)
      status_rgb_led = RED;
    else if (busy)
      status_rgb_led = YELLOW;
    else if (done)
      status_rgb_led = GREEN;
    else if (idle)
      status_rgb_led = BLUE;
    else
      status_rgb_led = OFF;
  end
endmodule
