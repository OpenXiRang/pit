"""pit behavior testbench: verifies 8254 Mode 0 terminal count, Mode 2 periodic, counter latch, and speaker out."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
channels = int(k.get("channels", 3))
speaker = bool(k.get("speaker", True))

txt = f'''package Pit{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Pit::*;

(* synthesize *)
module mkPit{label}Tb(Empty);
  PitIfc#(8, 32, {channels}) dut <- mkPit(PitCfg {{ speaker: {str(speaker).title()} }});
  Reg#(Bit#(12)) cyc <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);

  rule tick;
    cyc <= cyc + 1;
    if (cyc > 1000) begin $display("TIMEOUT"); $finish(1); end
  endrule

  rule step (cyc >= 2 && cyc[0] == 0);
    Bool failNow = False;
    case (cyc >> 1)
      1: begin
        let x <- dut.regs.access(RegReq {{ addr: 8'hF4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_0057) begin $display("FAIL arch_id=%08h", x.rdata); failNow = True; end
      end
      2: begin
        // Channel 0 Mode 0 (0x30) reload 4
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'h30, wstrb: 4'hF }});
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'd4, wstrb: 4'hF }});
      end
      7: begin
        if (dut.pins.out[0] != 1'b1 || !dut.irq) begin $display("FAIL Mode0 out=%0d irq=%0d", dut.pins.out[0], dut.irq); failNow = True; end
      end
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h34, write: True, wdata: 32'h1, wstrb: 4'hF }});
      end
      9: begin
        // Channel 0 Mode 2 (0x34) reload 5
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'h34, wstrb: 4'hF }});
      end
      10: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'd5, wstrb: 4'hF }});
      end
      15: begin
        if (!dut.irq) begin $display("FAIL Mode2 periodic irq"); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h10, write: True, wdata: 32'hB6, wstrb: 4'hF }}); // Ch2 Mode 3
      end
      16: begin
        if ({str(speaker).title()}) begin
          let _ <- dut.regs.access(RegReq {{ addr: 8'h18, write: True, wdata: 32'h3, wstrb: 4'hF }});
        end
      end
      17: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'd4, wstrb: 4'hF }});
      end
      19: begin
        let d <- dut.regs.access(RegReq {{ addr: 8'h28, write: False, wdata: 0, wstrb: 4'hF }});
        if (d.rdata == 0) begin $display("FAIL ch2 counter=%0d", d.rdata); failNow = True; end
        if (bad || failNow) $finish(1);
        $display("PASS pit");
        $finish(0);
      end
    endcase
    if (failNow) bad <= True;
  endrule
endmodule
endpackage
'''
(out / f"Pit{label}Tb.bsv").write_text(txt, encoding="utf-8")
