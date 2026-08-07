`timescale 1ns/1ps

module mmaccel_status_rgb_tb;
  logic aresetn;
  logic idle;
  logic busy;
  logic done;
  logic protocol_error;
  logic override_enable;
  logic [2:0] override_rgb;
  logic [2:0] status_rgb_led;

  mmaccel_status_rgb dut (.*);

  task automatic check_rgb(input logic [2:0] expected, input string state);
    #1;
    if (status_rgb_led !== expected)
      $fatal(1, "%s: expected RGB %03b, got %03b", state, expected,
             status_rgb_led);
  endtask

  initial begin
    aresetn = 0;
    idle = 0;
    busy = 0;
    done = 0;
    protocol_error = 0;
    override_enable = 0;
    override_rgb = 0;
    check_rgb(3'b000, "reset");

    aresetn = 1;
    idle = 1;
    check_rgb(3'b100, "idle");
    idle = 0;
    busy = 1;
    check_rgb(3'b011, "busy");
    busy = 0;
    done = 1;
    check_rgb(3'b010, "done");
    protocol_error = 1;
    check_rgb(3'b001, "error priority");

    override_enable = 1;
    override_rgb = 3'b101;
    check_rgb(3'b101, "software override");
    aresetn = 0;
    check_rgb(3'b000, "reset priority");
    $display("PASS mmaccel_status_rgb state mapping");
    $finish;
  end
endmodule
