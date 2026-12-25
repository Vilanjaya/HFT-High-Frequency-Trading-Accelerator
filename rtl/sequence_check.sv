// Uses the packet sequence numbers to drop repeats and notice missing packets.
// The exchange sends everything twice (feeds A and B), so whichever copy
// arrives first is used and the other one is dropped here.
module sequence_check (
    input  logic        clk,
    input  logic        rst,

    input  logic        in_valid,
    input  logic [7:0]  in_data,
    input  logic        in_header,      // in_data belongs to the packet header
    input  logic [3:0]  offset,

    output logic        drop,           // ignore the rest of this packet
    output logic        repeated,       // one clock pulses
    output logic        missed
);

    logic [15:0] version, last_version;
    logic [31:0] sequence_number, last_sequence;
    logic        started, same_version, not_newer, is_next;

    always_ff @(posedge clk) begin
        repeated <= 1'b0;
        missed   <= 1'b0;

        // The numbers are complete after byte 7 and are used at byte 15
        same_version <= version == last_version;
        not_newer    <= sequence_number <= last_sequence;
        is_next      <= sequence_number == last_sequence + 1;

        if (rst) begin
            started <= 1'b0;
            drop    <= 1'b0;
        end else if (in_valid && in_header) begin
            case (offset)
                4'd0: drop <= 1'b0;
                4'd2, 4'd3: version <= {in_data, version[15:8]};
                4'd4, 4'd5, 4'd6, 4'd7: sequence_number <= {in_data, sequence_number[31:8]};
                4'd15: begin
                    // Heartbeats use number 0 and are not counted
                    if (sequence_number != 0) begin
                        if (started && same_version && not_newer) begin
                            drop     <= 1'b1;
                            repeated <= 1'b1;
                        end else begin
                            missed        <= started && !(same_version && is_next);
                            started       <= 1'b1;
                            last_version  <= version;
                            last_sequence <= sequence_number;
                        end
                    end
                end
                default: ;
            endcase
        end
    end

endmodule
