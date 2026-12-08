package Pit;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import PitRegs::*;

typedef struct {
  Bool speaker;
} PitCfg;

interface PitPins#(numeric type channels);
  (* always_ready, result = "pit_out" *) method Bit#(channels) out;
  (* always_ready, result = "spkr_out" *) method Bit#(1) spkr;
endinterface

interface PitIfc#(numeric type aw, numeric type dw, numeric type channels);
  interface RegIf#(aw, dw) regs;
  interface PitPins#(channels) pins;
  (* always_ready *) method Bool irq;
endinterface

module mkPit#(PitCfg cfg)(PitIfc#(aw, dw, channels))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw),
              Add#(_w0, 2, dw), Add#(_w1, 4, dw), Add#(_w2, 8, dw),
              Add#(_w3, 16, dw), Add#(_w4, 32, dw),
              Add#(_i0, TLog#(TAdd#(channels, 1)), 8));

  PitRegsIfc#(aw, dw, channels) r <- mkPitRegs(PitRegsCfg { speaker: cfg.speaker });

  Integer nCh = valueOf(channels);

  Vector#(channels, Reg#(Bit#(16))) cntR     <- replicateM(mkConfigReg(0));
  Vector#(channels, Reg#(Bit#(16))) reloadR  <- replicateM(mkConfigReg(0));
  Vector#(channels, Reg#(Bit#(16))) latchR   <- replicateM(mkConfigReg(0));
  Vector#(channels, Reg#(Bool))     latchedR <- replicateM(mkConfigReg(False));
  Vector#(channels, Reg#(Bit#(3)))  modeR    <- replicateM(mkConfigReg(0));
  Vector#(channels, Reg#(Bool))     runR     <- replicateM(mkConfigReg(False));
  Vector#(channels, Reg#(Bit#(1)))  outR     <- replicateM(mkConfigReg(0));

  Reg#(Bool)     irqR         <- mkConfigReg(False);
  Reg#(Bool)     pitCtrlP[2]  <- mkCReg(2, False);
  Reg#(Bit#(8))  pitCtrlV[2]  <- mkCReg(2, 0);
  Reg#(Bool)     pitDataP[2]  <- mkCReg(2, False);
  Reg#(Bit#(4))  pitDataCh[2] <- mkCReg(2, 0);
  Reg#(Bit#(16)) pitDataV[2]  <- mkCReg(2, 0);
  Reg#(Bool)     pitClrP[2]   <- mkCReg(2, False);

  Vector#(channels, Bit#(32)) cntView;
  for (Integer i = 0; i < nCh; i = i + 1)
    cntView[i] = zeroExtend(latchedR[i] ? latchR[i] : cntR[i]);

  Bit#(channels) outVec;
  for (Integer i = 0; i < nCh; i = i + 1)
    outVec[i] = outR[i];

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nc16 = fromInteger(nCh);
    r.arch_id_in(32'h0600_0057);
    r.cap_in({ 15'b0, pack(cfg.speaker), nc16 });
    r.version_in(32'h0001_0000);
    r.ch_cnt_in(cntView);
  endrule

  rule step_cnt;
    Bool swLoad = pitDataP[0];
    Bool swCtrl = pitCtrlP[0];
    Bool clrIrq = pitClrP[0];
    if (swLoad) pitDataP[0] <= False;
    if (swCtrl) pitCtrlP[0] <= False;
    if (clrIrq) pitClrP[0]  <= False;

    Bit#(1) irqRaise = 0;
    for (Integer i = 0; i < nCh; i = i + 1) begin
      Bool myCtrl = swCtrl && (pitCtrlV[0][7:6] == fromInteger(i));
      Bool myData = swLoad && (pitDataCh[0] == fromInteger(i));
      Bool gateOn = (r.gate[i] == 1'b1) && (!cfg.speaker || i != 2 || r.speaker[0] == 1'b1);
      if (myCtrl) begin
        Bit#(2) rw = pitCtrlV[0][5:4];
        Bit#(3) md = pitCtrlV[0][3:1];
        if (rw == 2'b00) begin
          latchR[i]   <= cntR[i];
          latchedR[i] <= True;
        end else begin
          modeR[i] <= md;
          outR[i]  <= (md == 3'b000) ? 1'b0 : 1'b1;
          runR[i]  <= False;
        end
      end else if (myData) begin
        Bit#(16) ld = (pitDataV[0] == 0) ? 16'd1 : pitDataV[0];
        reloadR[i] <= ld;
        cntR[i]    <= ld;
        runR[i]    <= True;
        latchedR[i] <= False;
        if (modeR[i] == 3'b000) outR[i] <= 1'b0;
        else outR[i] <= 1'b1;
      end else if (runR[i] && gateOn) begin
        if (cntR[i] <= 1) begin
          if (modeR[i] == 3'b000) begin
            cntR[i] <= 0;
            outR[i] <= 1'b1;
            runR[i] <= False;
            if (i == 0) irqRaise = 1'b1;
          end else if (modeR[i] == 3'b010) begin
            cntR[i] <= reloadR[i];
            outR[i] <= 1'b1;
            if (i == 0) irqRaise = 1'b1;
          end else begin
            cntR[i] <= reloadR[i];
            outR[i] <= ~outR[i];
            if (i == 0 && outR[0] == 1'b1) irqRaise = 1'b1;
          end
        end else begin
          Bit#(16) nx = cntR[i] - 1;
          cntR[i] <= nx;
          if (modeR[i] == 3'b010 && nx == 1) outR[i] <= 1'b0;
          else if (modeR[i] == 3'b011 && nx <= (reloadR[i] >> 1)) outR[i] <= 1'b0;
        end
      end
    end
    if (irqRaise == 1'b1) irqR <= True;
    else if (clrIrq) irqR <= False;
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write) begin
        Bit#(32) v = truncate(req.wdata);
        if (a == 8'h34 && v[0] == 1'b1) begin
          pitClrP[1] <= True;
        end else if (a == 8'h10) begin
          pitCtrlP[1] <= True;
          pitCtrlV[1] <= v[7:0];
        end else if (a[1:0] == 2'b00 && (a >> 2) < fromInteger(nCh)) begin
          pitDataP[1]  <= True;
          pitDataCh[1] <= truncate(a >> 2);
          pitDataV[1]  <= v[15:0];
        end
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface
  interface PitPins pins;
    method Bit#(channels) out = outVec;
    method Bit#(1) spkr = (cfg.speaker && r.speaker == 2'b11) ? outR[2] : 1'b0;
  endinterface
  method Bool irq = irqR;
endmodule

endpackage
