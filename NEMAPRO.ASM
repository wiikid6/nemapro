;**************************************************************
;  NEMAPRO.ASM  -  C. elegans connectome worm for CP/M 2.2
;
;  A port of the nanotode simulator (github nategri/nanotode)
;  to the Kaypro 10 (Z80, 64K, 80x24 screen).  The full worm
;  nervous system - 299 neurons, 98 muscle cells and 3683
;  synapses - runs every tick using the same leaky integrate-
;  and-fire rules as connectome.c.  Its muscles steer a worm
;  around a field of rocks:
;    - left minus right muscle tension turns the head
;    - total body muscle tension sets the crawl speed
;    - A-type motor neurons above 19% (the robot threshold
;      from the nanotode project) make it crawl backwards
;    - chemotaxis (food) neurons are stimulated normally;
;      the nose-touch neurons fire when a rock is ahead
;
;  8080 code, Intel mnemonics.  Build on the Kaypro with:
;       A>ASM NEMAPRO
;       A>LOAD NEMAPRO
;       A>NEMAPRO
;
;  Keys:  Q quit   N new field   T touch the nose
;         + / - speed            SPACE pause
;
;  Patch bytes (DDT):  0103H inverse-video rocks (1=yes)
;                      0104H hide cursor ESC C4  (1=yes)
;**************************************************************
;
NEUR    EQU     299             ;neuron cells (ROM word 0)
NMUS    EQU     98              ;muscle cells
THRESH  EQU     30              ;firing threshold
MAXIDL  EQU     10              ;idle ticks before reset
NSEG    EQU     10              ;worm segments on screen
HIST    EQU     64              ;trail ring buffer size
HMASK   EQU     63
REVTH   EQU     4087            ;EMA >= this means reverse
RCOST   EQU     240             ;distance cost of a reverse step
BURN    EQU     100             ;warm-up ticks
ESC     EQU     1BH
CLS     EQU     1AH
;
        ORG     100H
        JMP     START
CFGINV: DB      1               ;0103H: 1=inverse rocks, 0='#'
CFGCUR: DB      1               ;0104H: 1=hide cursor
;
;--------------------------------------------------------------
; Start-up
;--------------------------------------------------------------
START:  LXI     SP,STACK
        LHLD    1               ;BIOS warm boot entry
        INX     H
        INX     H
        INX     H
        SHLD    CONSTV+1        ;+3 console status
        INX     H
        INX     H
        INX     H
        SHLD    CONINV+1        ;+6 console in
        INX     H
        INX     H
        INX     H
        SHLD    CONOV+1         ;+9 console out
        LXI     H,DSTART        ;clear all variables
        LXI     B,DEND-DSTART
        CALL    ZERO
        LXI     H,FLIST
        SHLD    FPTR
        MVI     A,5
        STA     SPD
        CALL    DECODE
        CALL    INTRO
        CALL    WARM
        CALL    NEWFLD
;
;--------------------------------------------------------------
; Main loop: keys, one neural tick, status line, delay
;--------------------------------------------------------------
MAIN:   CALL    KEYS
        LDA     PAUSED
        ORA     A
        JNZ     MAIN
        CALL    WSTEP
        CALL    STATUS
TICKDN: CALL    DELAY
        JMP     MAIN
;
;--------------------------------------------------------------
; BIOS vectors (filled in at start)
;--------------------------------------------------------------
CONSTV: JMP     0
CONINV: JMP     0
CONOV:  JMP     0
;
;--------------------------------------------------------------
; Console output helpers
;--------------------------------------------------------------
PUTC:   PUSH    B               ;print A, keeps BC DE HL
        PUSH    D
        PUSH    H
        MOV     C,A
        CALL    CONOV
        POP     H
        POP     D
        POP     B
        RET
;
PUTS:   MOV     A,M             ;print 0-terminated string at HL
        ORA     A
        RZ
        CALL    PUTC
        INX     H
        JMP     PUTS
;
GOTOXY: MVI     A,ESC           ;cursor to column B, row C
        CALL    PUTC
        MVI     A,'='
        CALL    PUTC
        MOV     A,C
        ADI     32
        CALL    PUTC
        MOV     A,B
        ADI     32
        JMP     PUTC
;
ESCSEQ: MOV     D,A             ;send ESC, char A, char E
        MVI     A,ESC           ;(keeps BC and HL)
        CALL    PUTC
        MOV     A,D
        CALL    PUTC
        MOV     A,E
        JMP     PUTC
;
INVON:  LDA     CFGINV
        ORA     A
        RZ
        MVI     A,'B'
        MVI     E,'0'
        JMP     ESCSEQ
;
INVOFF: LDA     CFGINV
        ORA     A
        RZ
        MVI     A,'C'
        MVI     E,'0'
        JMP     ESCSEQ
;
CUROFF: LDA     CFGCUR
        ORA     A
        RZ
        MVI     A,'C'
        MVI     E,'4'
        JMP     ESCSEQ
;
CURON:  LDA     CFGCUR
        ORA     A
        RZ
        MVI     A,'B'
        MVI     E,'4'
        JMP     ESCSEQ
;
ROCKCH: LDA     CFGINV          ;draw one rock cell
        ORA     A
        MVI     A,'#'
        JZ      PUTC
        CALL    INVON
        MVI     A,' '
        CALL    PUTC
        JMP     INVOFF
;
;--------------------------------------------------------------
; Memory helpers
;--------------------------------------------------------------
ZERO:   MOV     A,B             ;zero BC bytes at HL
        ORA     C
        RZ
        MVI     M,0
        INX     H
        DCX     B
        JMP     ZERO
;
COPY:   MOV     A,B             ;copy BC bytes HL -> DE
        ORA     C
        RZ
        MOV     A,M
        STAX    D
        INX     H
        INX     D
        DCX     B
        JMP     COPY
;
;--------------------------------------------------------------
; Intro screen; seeds the random generator from key timing
;--------------------------------------------------------------
INTRO:  CALL    CUROFF
        MVI     A,CLS
        CALL    PUTC
        LXI     H,ITEXT
        CALL    PUTS
        LXI     H,1
IWAIT:  INX     H
        PUSH    H
        CALL    CONSTV
        POP     H
        ORA     A
        JZ      IWAIT
        MOV     A,H
        ORA     L
        JNZ     ISEED
        INX     H
ISEED:  SHLD    SEED
        CALL    CONINV
        RET
;
WARM:   MVI     A,CLS
        CALL    PUTC
        LXI     H,WTEXT
        CALL    PUTS
        MVI     A,BURN
WARM1:  PUSH    PSW
        LXI     H,CHEMO
        CALL    CYCLE
        POP     PSW
        DCR     A
        JNZ     WARM1
        RET
;
;**************************************************************
; THE CONNECTOME  (mirrors connectome.c exactly)
;
; CUR, NXT and META are 512 bytes apart so one pointer can
; reach all three by adding 2 to H.
;**************************************************************
;
;
; CYCLE: one neural tick.  HL -> list of stimulated cell ids
;        (DW, ends with 0FFFFH).  Muscle totals for the tick are
;        left in MNXT (connectome.c copies them to "current").
;
CYCLE:  PUSH    H               ;muscles start each tick at 0
        LXI     H,MNXT
        MVI     C,2*NMUS
        XRA     A
CYZ:    MOV     M,A
        INX     H
        DCR     C
        JNZ     CYZ
        POP     H
CYST:   MOV     E,M             ;sensory stimulation
        INX     H
        MOV     D,M
        INX     H
        MOV     A,D
        ANA     E
        INR     A
        JZ      CYDIS
        PUSH    H
        XCHG
        CALL    PING
        POP     H
        JMP     CYST
;                               ;clear last tick's fired flags
CYDIS:  LXI     H,FLIST
CYF1:   XCHG
        LHLD    FPTR
        MOV     A,L
        CMP     E
        JNZ     CYF2
        MOV     A,H
        CMP     D
        JZ      CYF3
CYF2:   XCHG
        MOV     E,M
        INX     H
        MOV     D,M
        INX     H
        LDAX    D
        ANI     7FH
        STAX    D
        JMP     CYF1
CYF3:   LXI     H,FLIST
        SHLD    FPTR
;                               ;discharge neurons over threshold
        LXI     H,CUR
CYD1:   MOV     A,M             ;fires if 31..127: test value+128
        XRI     80H             ;(signed) against 128+31
        CPI     80H+THRESH+1
        JNC     CYFIRE
CYD2:   INX     H
        MOV     A,L
        CPI     (CUR+NEUR) AND 0FFH
        JNZ     CYD1
        MOV     A,H
        CPI     (CUR+NEUR) SHR 8
        JNZ     CYD1
        JMP     CYIDL
CYFIRE: PUSH    H               ;fire: send weights, reset to 0
        MOV     A,L
        SUI     CUR AND 0FFH
        MOV     L,A
        MOV     A,H
        SBI     CUR SHR 8
        MOV     H,A             ;HL = neuron number
        CALL    PING
        POP     H
        INR     H               ;NXT = CUR+512
        INR     H
        MVI     M,0
        INR     H               ;META = CUR+1024
        INR     H
        MVI     M,80H           ;flag: discharged this tick
        XCHG                    ;remember it for next tick
        LHLD    FPTR
        MOV     M,E
        INX     H
        MOV     M,D
        INX     H
        SHLD    FPTR
        XCHG
        DCR     H
        DCR     H
        DCR     H
        DCR     H
        JMP     CYD2
;                               ;idle neurons fall back to zero,
;                               ;and next becomes current
CYIDL:  LXI     H,META          ;HL = META, DE = CUR, BC = NXT
        LXI     D,CUR
        LXI     B,NXT
IDL1:   LDAX    B               ;A = next
        XCHG
        CMP     M               ;same as current?
        XCHG
        JNZ     IDLNE
        INR     M               ;one more idle tick
        MOV     A,M
        ANI     7FH
        CPI     MAXIDL+1
        JNC     IDLRS
IDLNX:  INX     B
        INX     D
        INX     H
        MOV     A,L
        CPI     (META+NEUR) AND 0FFH
        JNZ     IDL1
        MOV     A,H
        CPI     (META+NEUR) SHR 8
        JNZ     IDL1
        RET
IDLNE:  STAX    D               ;changed: current = next
        MOV     A,M
        ANI     7FH
        CPI     MAXIDL+1
        JNC     IDLRS
        MOV     A,M             ;idle count back to 0
        ANI     80H
        MOV     M,A
        JMP     IDLNX
IDLRS:  MOV     A,M             ;idle too long: state to 0
        ANI     80H
        MOV     M,A
        XRA     A
        STAX    B
        STAX    D
        JMP     IDLNX
;
; PING: add every synapse weight of neuron HL into next state.
;       Uses the records made by DECODE: address of the target
;       cell (bit 15 set if the weight is negative), weight.
;
PING:   PUSH    H
        LXI     D,CTAB
        DAD     D
        MOV     B,M             ;B = synapse count
        POP     H
        DAD     H
        LXI     D,PTAB
        DAD     D
        MOV     A,M
        INX     H
        MOV     H,M
        MOV     L,A             ;HL -> records
        MOV     A,B
        ORA     A
        RZ
PL:     MOV     E,M
        INX     H
        MOV     A,M
        INX     H
        MOV     C,M             ;C = weight
        INX     H
        ORA     A
        JM      PNEG
        CPI     MHI             ;muscle?
        JNC     PMUP
        MOV     D,A             ;neuron, weight >= 0:
        LDAX    D               ;saturating add done on
        XRI     80H             ;value+128 (0..255)
        ADD     C
        JNC     PP1
        MVI     A,0FFH
PP1:    XRI     80H
        STAX    D
        DCR     B
        JNZ     PL
        RET
PNEG:   ANI     7FH
        CPI     MHI
        JNC     PMUN
        MOV     D,A             ;neuron, weight < 0
        LDAX    D
        XRI     80H
        ADD     C
        JC      PN1
        XRA     A
PN1:    XRI     80H
        STAX    D
        DCR     B
        JNZ     PL
        RET
PMUP:   MOV     D,A             ;muscle, 16-bit add
        LDAX    D
        ADD     C
        STAX    D
        INX     D
        LDAX    D
        ACI     0
        STAX    D
        DCR     B
        JNZ     PL
        RET
PMUN:   MOV     D,A
        LDAX    D
        ADD     C
        STAX    D
        INX     D
        LDAX    D
        ACI     0FFH
        STAX    D
        DCR     B
        JNZ     PL
        RET
;
; DECODE: unpack NEURAL ROM into PTAB/CTAB and 3-byte records.
;         Same synapses in the same order as connectome.c.
;
DECODE: LXI     H,DEC
        SHLD    DPTR
        LXI     H,0
DC1:    SHLD    NI
        DAD     H               ;PTAB[i] = next record
        LXI     D,PTAB
        DAD     D
        XCHG
        LHLD    DPTR
        XCHG
        MOV     M,E
        INX     H
        MOV     M,D
        LHLD    NI              ;count = ROM[i+2]-ROM[i+1]
        DAD     H
        LXI     D,ROM+2
        DAD     D
        MOV     E,M
        INX     H
        MOV     D,M
        INX     H
        MOV     A,M
        SUB     E
        MOV     B,A
        PUSH    D
        LHLD    NI
        LXI     D,CTAB
        DAD     D
        MOV     M,B
        POP     H
        DAD     H
        LXI     D,ROM
        DAD     D               ;HL -> ROM synapse words
        MOV     A,B
        ORA     A
        JZ      DC3
DC2:    MOV     A,M             ;low byte: id bit 8 + weight
        INX     H
        MOV     E,M             ;high byte: id bits 0-7
        INX     H
        PUSH    H
        PUSH    B
        MVI     D,0
        MOV     C,A
        ORA     A
        JP      DC2A
        INR     D
DC2A:   MOV     A,C
        ANI     7FH
        MOV     C,A
        ANI     40H             ;sign-extend 7-bit weight
        MOV     A,C
        JZ      DC2B
        ORI     80H
DC2B:   MOV     C,A
        MOV     A,E             ;neuron or muscle?
        SUI     NEUR AND 0FFH
        MOV     L,A
        MOV     A,D
        SBI     NEUR SHR 8
        MOV     H,A
        JNC     DCMUS
        LXI     H,NXT
        DAD     D
        JMP     DC2C
DCMUS:  DAD     H
        LXI     D,MNXT
        DAD     D
DC2C:   MOV     A,C
        ORA     A
        JP      DC2D
        MOV     A,H
        ORI     80H
        MOV     H,A
DC2D:   XCHG
        LHLD    DPTR
        MOV     M,E
        INX     H
        MOV     M,D
        INX     H
        MOV     M,C
        INX     H
        SHLD    DPTR
        POP     B
        POP     H
        DCR     B
        JNZ     DC2
DC3:    LHLD    NI
        INX     H
        MOV     A,L
        CPI     NEUR AND 0FFH
        JNZ     DC1
        MOV     A,H
        CPI     NEUR SHR 8
        JNZ     DC1
        RET
;
;**************************************************************
; THE WORM
;**************************************************************
;
; WSTEP: one tick of brain and body
;
WSTEP:  LDA     TOUCH           ;stimulus: nose touch or food
        MOV     B,A
        LDA     POKE
        ORA     B
        JZ      WS0
        MVI     A,1
WS0:    STA     SENSE
        LDA     POKE
        ORA     A
        JZ      WS1
        DCR     A
        STA     POKE
WS1:    LDA     SENSE
        ORA     A
        LXI     H,CHEMO
        JZ      WS2
        LXI     H,NOSE
WS2:    CALL    CYCLE
        LHLD    TICK
        INX     H
        SHLD    TICK
;                               ;muscle totals, 6x neck weight
        LXI     D,LNECKT
        MVI     B,8
        CALL    MSUM
        CALL    MUL6
        PUSH    H
        LXI     D,LBODYT
        MVI     B,30
        CALL    MSUM
        POP     D
        DAD     D
        SHLD    LTOT
        LXI     D,RNECKT
        MVI     B,8
        CALL    MSUM
        CALL    MUL6
        PUSH    H
        LXI     D,RBODYT
        MVI     B,30
        CALL    MSUM
        POP     D
        DAD     D
        SHLD    RTOT
;                               ;heading += left - right
        LDA     RTOT
        MOV     B,A
        LDA     LTOT
        SUB     B
        MOV     B,A
        LDA     ANG
        ADD     B
        STA     ANG
;                               ;A-type motor neurons -> reverse
        LXI     D,AMOTT
        MVI     B,21
        LXI     H,SLINE+23
        CALL    CNTF
        LHLD    EMA             ;EMA = EMA - EMA/16 + n*64
        MOV     D,H
        MOV     E,L
        MVI     B,4
WSH:    ORA     A
        MOV     A,H
        RAR
        MOV     H,A
        MOV     A,L
        RAR
        MOV     L,A
        DCR     B
        JNZ     WSH
        MOV     A,E
        SUB     L
        MOV     E,A
        MOV     A,D
        SBB     H
        MOV     D,A
        MOV     L,C
        MVI     H,0
        DAD     H
        DAD     H
        DAD     H
        DAD     H
        DAD     H
        DAD     H
        DAD     D
        SHLD    EMA
        MOV     A,L
        SUI     REVTH AND 0FFH
        MOV     A,H
        SBI     REVTH SHR 8
        MVI     A,0
        JC      WSREV
        MVI     A,1
WSREV:  STA     REV
        LXI     D,BMOTT         ;B-type strip for the display
        MVI     B,18
        LXI     H,SLINE+49
        CALL    CNTF
;                               ;body tension -> distance
        LHLD    LTOT
        XCHG
        LHLD    RTOT
        DAD     D
        MOV     A,H
        ORA     A
        JM      WSNOD
        ORA     L
        JZ      WSNOD
        XCHG
        LHLD    DIST
        DAD     D
        MOV     A,L
        SUI     1000 AND 0FFH
        MOV     A,H
        SBI     1000 SHR 8
        JC      WSDST
        LXI     H,1000
WSDST:  SHLD    DIST
WSNOD:  LDA     ANG             ;octant = (ang+16)/32
        ADI     16
        RLC
        RLC
        RLC
        ANI     7
        STA     OCT
        LDA     REV
        ORA     A
        JNZ     WREV
;                               ;---- crawl forward ----
        CALL    HEADXY
        MOV     A,B
        STA     HX
        MOV     A,C
        STA     HY
        CALL    DXDY
        MOV     A,B
        ADD     D
        MOV     B,A
        STA     NX
        MOV     A,C
        ADD     E
        MOV     C,A
        STA     NY
        CALL    BLKD
        STA     NBLK
        XRA     A
        STA     TOUCH
        LDA     NBLK
        ORA     A
        JNZ     WFT
        MOV     A,B             ;look one more cell ahead
        ADD     D
        MOV     B,A
        MOV     A,C
        ADD     E
        MOV     C,A
        CALL    BLKD
        ORA     A
        JZ      WFM
WFT:    MVI     A,1
        STA     TOUCH
WFM:    LDA     NBLK
        ORA     A
        RNZ
        LDA     OCT             ;enough distance for this step?
        ADD     A
        MOV     E,A
        MVI     D,0
        LXI     H,COSTT
        DAD     D
        MOV     E,M
        INX     H
        MOV     D,M
        LHLD    DIST
        MOV     A,L
        SUB     E
        MOV     L,A
        MOV     A,H
        SBB     D
        MOV     H,A
        RC
        SHLD    DIST
        MVI     A,NSEG-1        ;remember old tail
        CALL    SEGXY
        MOV     A,B
        STA     OTX
        MOV     A,C
        STA     OTY
        LDA     HD              ;push new head
        INR     A
        ANI     HMASK
        STA     HD
        CALL    PADDR
        LDA     NX
        MOV     M,A
        LXI     D,HIST
        DAD     D
        LDA     NY
        MOV     M,A
        LDA     VALID
        CPI     HIST
        JNC     WF1
        INR     A
        STA     VALID
WF1:    LDA     OTX
        MOV     B,A
        LDA     OTY
        MOV     C,A
        CALL    REDRAW
        LDA     HX
        MOV     B,A
        LDA     HY
        MOV     C,A
        CALL    REDRAW
        LDA     NX
        MOV     B,A
        LDA     NY
        MOV     C,A
        JMP     REDRAW
;                               ;---- crawl backward ----
WREV:   CALL    HEADXY
        MOV     A,B
        STA     HX
        MOV     A,C
        STA     HY
        CALL    DXDY
        MOV     A,B
        ADD     D
        MOV     B,A
        MOV     A,C
        ADD     E
        MOV     C,A
        CALL    BLKD
        ORA     A
        MVI     A,0
        JZ      WR0
        MVI     A,1
WR0:    STA     TOUCH
        LDA     VALID
        CPI     NSEG+1
        JC      WRX
        LDA     HD              ;tail backs into its old trail
        SUI     NSEG
        ANI     HMASK
        CALL    PXY
        JMP     WR2
WRX:    MVI     A,NSEG-1        ;no trail left: extend straight
        CALL    SEGXY
        MOV     A,B
        STA     NX
        MOV     A,C
        STA     NY
        MVI     A,NSEG-2
        CALL    SEGXY
        LDA     NX
        ADD     A
        SUB     B
        MOV     B,A
        LDA     NY
        ADD     A
        SUB     C
        MOV     C,A
WR2:    MOV     A,B
        STA     NX
        MOV     A,C
        STA     NY
        CALL    BLKD
        ORA     A
        RNZ
        LHLD    DIST
        MOV     A,L
        SUI     RCOST
        MOV     L,A
        MOV     A,H
        SBI     0
        MOV     H,A
        RC
        SHLD    DIST
        LDA     HD
        SUI     NSEG
        ANI     HMASK
        CALL    PADDR
        LDA     NX
        MOV     M,A
        LXI     D,HIST
        DAD     D
        LDA     NY
        MOV     M,A
        LDA     HD
        DCR     A
        ANI     HMASK
        STA     HD
        LDA     VALID
        CPI     NSEG+1
        JC      WR3
        DCR     A
        STA     VALID
WR3:    LDA     HX
        MOV     B,A
        LDA     HY
        MOV     C,A
        CALL    REDRAW
        CALL    HEADXY
        CALL    REDRAW
        LDA     NX
        MOV     B,A
        LDA     NY
        MOV     C,A
        JMP     REDRAW
;
; MSUM: HL = sum of muscle values over B byte offsets at DE
;
MSUM:   LXI     H,0
MSUM1:  LDAX    D
        INX     D
        PUSH    D
        PUSH    H
        MOV     L,A
        MVI     H,0
        DAD     H
        LXI     D,MNXT
        DAD     D
        MOV     E,M
        INX     H
        MOV     D,M
        POP     H
        DAD     D
        POP     D
        DCR     B
        JNZ     MSUM1
        RET
;
MUL6:   MOV     D,H             ;HL = HL*6
        MOV     E,L
        DAD     H
        DAD     D
        DAD     H
        RET
;
; CNTF: count fired cells in DW id list DE (B entries),
;       write '|' or '.' per cell at HL.  Returns C = count.
;
CNTF:   MVI     C,0
CNTF1:  PUSH    H
        LDAX    D
        MOV     L,A
        INX     D
        LDAX    D
        MOV     H,A
        INX     D
        PUSH    D
        LXI     D,META
        DAD     D
        MOV     A,M
        POP     D
        POP     H
        ORA     A
        MVI     A,'.'
        JP      CNTF2
        INR     C
        MVI     A,'|'
CNTF2:  MOV     M,A
        INX     H
        DCR     B
        JNZ     CNTF1
        RET
;
; Trail ring buffer: TRX[64] then TRY[64]
;
HEADXY: XRA     A               ;B,C = segment A (0 = head)
SEGXY:  MOV     B,A
        LDA     HD
        SUB     B
        ANI     HMASK
PXY:    CALL    PADDR           ;B,C = trail entry A
        MOV     B,M
        LXI     D,HIST
        DAD     D
        MOV     C,M
        RET
;
PADDR:  MOV     E,A             ;HL -> TRX[A]
        MVI     D,0
        LXI     H,TRX
        DAD     D
        RET
;
DXDY:   LDA     OCT             ;D,E = step for current octant
        MOV     E,A
        MVI     D,0
        LXI     H,DXT
        DAD     D
        MOV     A,M
        LXI     H,DYT
        DAD     D
        MOV     E,M
        MOV     D,A
        RET
;
; GADDR: HL -> GRID[C*80+B].  Keeps BC.
;
GADDR:  MOV     L,C
        MVI     H,0
        DAD     H
        DAD     H
        DAD     H
        DAD     H               ;16y
        MOV     D,H
        MOV     E,L
        DAD     H
        DAD     H               ;64y
        DAD     D               ;80y
        MOV     E,B
        MVI     D,0
        DAD     D
        LXI     D,GRID
        DAD     D
        RET
;
BLKD:   PUSH    D               ;A = rock/wall at B,C
        CALL    GADDR
        POP     D
        MOV     A,M
        RET
;
; WHAT: A = 2 if head at B,C, 1 if body, 0 if none.  Keeps BC.
;
WHAT:   LDA     HD
        MOV     E,A
        MVI     D,0
WH1:    MOV     A,E
        SUB     D
        ANI     HMASK
        PUSH    D
        MOV     E,A
        MVI     D,0
        LXI     H,TRX
        DAD     D
        MOV     A,M
        CMP     B
        JNZ     WH2
        LXI     H,TRY
        DAD     D
        MOV     A,M
        CMP     C
        JNZ     WH2
        POP     D
        MOV     A,D
        ORA     A
        MVI     A,2
        RZ
        MVI     A,1
        RET
WH2:    POP     D
        INR     D
        MOV     A,D
        CPI     NSEG
        JC      WH1
        XRA     A
        RET
;
; REDRAW: repaint screen cell B,C from the world state
;
REDRAW: CALL    GOTOXY
        CALL    WHAT
        ORA     A
        JZ      RDGRD
        CPI     2
        MVI     A,'@'
        JZ      PUTC
        MVI     A,'o'
        JMP     PUTC
RDGRD:  CALL    GADDR
        MOV     A,M
        ORA     A
        MVI     A,' '
        JZ      PUTC
        JMP     ROCKCH
;
;--------------------------------------------------------------
; Field: random rocks, border, worm at rest in the middle
;--------------------------------------------------------------
NEWFLD: LXI     H,GRID
        LXI     B,1920
        CALL    ZERO
        MVI     B,0             ;top and bottom walls
NF1:    MVI     C,1
        CALL    GADDR
        MVI     M,1
        MVI     C,22
        CALL    GADDR
        MVI     M,1
        INR     B
        MOV     A,B
        CPI     80
        JC      NF1
        MVI     C,1             ;side walls
NF2:    MVI     B,0
        CALL    GADDR
        MVI     M,1
        MVI     B,79
        CALL    GADDR
        MVI     M,1
        INR     C
        MOV     A,C
        CPI     23
        JC      NF2
        MVI     A,14
        STA     ROCKS
NF3:    CALL    RAND            ;x = 2+(r&63)+((r>>6)&15)
        MOV     A,H
        ANI     3
        ADD     A
        ADD     A
        MOV     B,A
        MOV     A,L
        RLC
        RLC
        ANI     3
        ORA     B
        MOV     B,A
        MOV     A,L
        ANI     3FH
        ADD     B
        ADI     2
        STA     RX
        MOV     A,H             ;y = 2+((r>>10)&31)
        RRC
        RRC
        ANI     1FH
        ADI     2
        STA     RY
        CALL    RAND            ;w = 2+(r&7)
        MOV     A,L
        ANI     7
        ADI     2
        STA     RW
        CALL    RAND            ;h = 1+(r&3)
        MOV     A,L
        ANI     3
        INR     A
        STA     RH
        LDA     RW              ;x+w > 78 ?
        MOV     B,A
        LDA     RX
        ADD     B
        CPI     79
        JNC     NF3
        MOV     D,A             ;D = x+w
        LDA     RH              ;y+h > 21 ?
        MOV     B,A
        LDA     RY
        ADD     B
        CPI     22
        JNC     NF3
        MOV     E,A             ;E = y+h
        LDA     RX              ;keep the start area clear
        CPI     48
        JNC     NF4
        MOV     A,D
        CPI     31
        JC      NF4
        LDA     RY
        CPI     14
        JNC     NF4
        MOV     A,E
        CPI     10
        JNC     NF3
NF4:    LDA     RY
        MOV     C,A
NF5:    LDA     RX
        MOV     B,A
        LDA     RW
        PUSH    PSW
NF6:    PUSH    B
        CALL    GADDR
        POP     B
        MVI     M,1
        INR     B
        POP     PSW
        DCR     A
        PUSH    PSW
        JNZ     NF6
        POP     PSW
        INR     C
        LDA     RY
        MOV     B,A
        LDA     RH
        ADD     B
        CMP     C
        JNZ     NF5
        LDA     ROCKS
        DCR     A
        STA     ROCKS
        JNZ     NF3
;                               ;worm lies east-west, head east
        XRA     A
        MVI     B,35
NF7:    PUSH    PSW
        CALL    PADDR
        MOV     M,B
        LXI     D,HIST
        DAD     D
        MVI     M,11
        INR     B
        POP     PSW
        INR     A
        CPI     NSEG
        JC      NF7
        MVI     A,NSEG-1
        STA     HD
        MVI     A,NSEG
        STA     VALID
        XRA     A
        STA     ANG
        STA     TOUCH
        STA     POKE
        LXI     H,0
        SHLD    DIST
;                               ;---- draw it all ----
        MVI     A,CLS
        CALL    PUTC
        LXI     H,TTEXT
        CALL    PUTS
        MVI     C,1
NF8:    MVI     B,0
        CALL    GOTOXY
        XRA     A
        STA     ATTR
NF9:    CALL    GADDR
        MOV     A,M
        ORA     A
        JZ      NF10
        LDA     CFGINV
        ORA     A
        MVI     A,'#'
        JZ      NF12
        LDA     ATTR
        ORA     A
        JNZ     NF11
        CALL    INVON
        MVI     A,1
        STA     ATTR
        JMP     NF11
NF10:   LDA     ATTR
        ORA     A
        JZ      NF11
        CALL    INVOFF
        XRA     A
        STA     ATTR
NF11:   MVI     A,' '
NF12:   CALL    PUTC
        INR     B
        MOV     A,B
        CPI     80
        JC      NF9
        LDA     ATTR
        ORA     A
        CNZ     INVOFF
        INR     C
        MOV     A,C
        CPI     23
        JC      NF8
        MVI     A,NSEG-1        ;draw the worm tail first
NF13:   PUSH    PSW
        CALL    SEGXY
        CALL    REDRAW
        POP     PSW
        DCR     A
        JP      NF13
        CALL    STATUS
        LDA     PAUSED
        ORA     A
        RZ
        LXI     H,PTEXT
        JMP     KP1
;
; RAND: 16-bit xorshift (7,9,8).  Returns HL.
;
RAND:   LHLD    SEED
        MOV     A,H             ;s ^= s<<7
        RRC
        ANI     80H
        MOV     B,A
        MOV     A,L
        ORA     A
        RAR
        ORA     B
        XRA     H
        MOV     H,A
        MOV     A,L
        RRC
        ANI     80H
        XRA     L
        MOV     L,A
        MOV     A,H             ;s ^= s>>9
        ORA     A
        RAR
        XRA     L
        MOV     L,A
        XRA     H               ;s ^= s<<8
        MOV     H,A
        SHLD    SEED
        RET
;
;--------------------------------------------------------------
; Status line, row 23
;--------------------------------------------------------------
STATUS: LHLD    TICK
        LXI     D,SLINE+2
        LXI     B,10000
        CALL    DIGIT
        LXI     B,1000
        CALL    DIGIT
        LXI     B,100
        CALL    DIGIT
        LXI     B,10
        CALL    DIGIT
        LXI     B,1
        CALL    DIGIT
        LXI     H,FWDTXT
        LDA     REV
        ORA     A
        JZ      ST1
        LXI     H,REVTXT
ST1:    LXI     D,SLINE+9
        LXI     B,3
        CALL    COPY
        LXI     H,FODTXT
        LDA     SENSE
        ORA     A
        JZ      ST2
        LXI     H,TCHTXT
ST2:    LXI     D,SLINE+14
        LXI     B,5
        CALL    COPY
        LDA     SPD
        ADI     '0'
        STA     SLINE+74
        MVI     B,0
        MVI     C,23
        CALL    GOTOXY
        LXI     H,SLINE
        JMP     PUTS
;
DIGIT:  MVI     A,'0'-1         ;digit of HL / BC into (DE)
DIG1:   INR     A
        PUSH    PSW
        MOV     A,L
        SUB     C
        MOV     L,A
        MOV     A,H
        SBB     B
        MOV     H,A
        JC      DIG2
        POP     PSW
        JMP     DIG1
DIG2:   DAD     B
        POP     PSW
        STAX    D
        INX     D
        RET
;
;--------------------------------------------------------------
; Keyboard
;--------------------------------------------------------------
KEYS:   CALL    CONSTV
        ORA     A
        RZ
        CALL    CONINV
        ANI     7FH
        CPI     'a'
        JC      K1
        CPI     'z'+1
        JNC     K1
        SUI     32
K1:     CPI     'Q'
        JZ      QUIT
        CPI     3
        JZ      QUIT
        CPI     'N'
        JZ      NEWFLD
        CPI     'T'
        JZ      KTCH
        CPI     ' '
        JZ      KPAUS
        CPI     '+'
        JZ      KFAST
        CPI     '='
        JZ      KFAST
        CPI     '-'
        JZ      KSLOW
        CPI     '_'
        JZ      KSLOW
        RET
KTCH:   MVI     A,30
        STA     POKE
        RET
KPAUS:  LDA     PAUSED
        XRI     1
        STA     PAUSED
        LXI     H,PTEXT
        JNZ     KP1
        LXI     H,NPTEXT
KP1:    MVI     B,73
        MVI     C,0
        CALL    GOTOXY
        JMP     PUTS
KFAST:  LDA     SPD
        CPI     9
        RNC
        INR     A
        STA     SPD
        RET
KSLOW:  LDA     SPD
        CPI     2
        RC
        DCR     A
        STA     SPD
        RET
;
QUIT:   CALL    CURON
        MVI     A,CLS
        CALL    PUTC
        JMP     0
;
; DELAY: pause between ticks, set by the speed keys
;
DELAY:  LDA     SPD             ;milliseconds from DLYT
        MOV     E,A
        MVI     D,0
        LXI     H,DLYT-1
        DAD     D
        MOV     B,M
        MOV     A,B
        ORA     A
        RZ
DLY2:   LXI     D,166           ;about 1 ms at 4 MHz
DLY3:   DCX     D
        MOV     A,D
        ORA     E
        JNZ     DLY3
        DCR     B
        JNZ     DLY2
        RET
;
;--------------------------------------------------------------
; Text
;--------------------------------------------------------------
ITEXT:  DB      ESC,'=',33,32
        DB      'NEMATODE - a C. elegans nervous system for CP/M',13,10
        DB      13,10
        DB      'This is the nanotode connectome: 299 neurons, 98 muscle'
        DB      ' cells and',13,10
        DB      '3683 synapses from the OpenWorm wiring data, running in'
        DB      ' real time',13,10
        DB      'with leaky integrate-and-fire neurons.',13,10
        DB      13,10
        DB      'Its food-seeking (chemotaxis) neurons are stimulated as'
        DB      ' it crawls.',13,10
        DB      'When a rock is right in front of it, its nose-touch'
        DB      ' neurons fire',13,10
        DB      'instead.  Nothing about the steering is scripted:'
        DB      ' left/right muscle',13,10
        DB      'tension turns it and the A-type motor neurons decide'
        DB      ' when to back up.',13,10
        DB      13,10
        DB      'Status line:  A[...] and B[...] show each A- and'
        DB      ' B-type motor neuron',13,10
        DB      'firing this tick.  FOOD/TOUCH is the sense being'
        DB      ' stimulated.',13,10
        DB      13,10
        DB      'Keys:  Q quit   N new field   T touch nose   + - speed'
        DB      '   SPACE pause',13,10
        DB      13,10
        DB      'Press any key to start...',0
WTEXT:  DB      ESC,'=',43,48
        DB      'Warming up the connectome...',0
TTEXT:  DB      ESC,'=',32,32
        DB      'NEMATODE  C. elegans connectome    Q)uit N)ew T)ouch'
        DB      ' +-)speed',0
PTEXT:  DB      'PAUSED',0
NPTEXT: DB      '      ',0
FWDTXT: DB      'FWD'
REVTXT: DB      'REV'
FODTXT: DB      'FOOD '
TCHTXT: DB      'TOUCH'
SLINE:  DB      'T:00000  FWD  FOOD   A[.....................]  B['
        DB      '..................]  SPD 5',0
;
;--------------------------------------------------------------
; Tables
;--------------------------------------------------------------
DXT:    DB      1,1,0,0FFH,0FFH,0FFH,0,1
DYT:    DB      0,0FFH,0FFH,0FFH,0,1,1,1
COSTT:  DW      160,360,320,360,160,360,320,360
DLYT:   DB      200,120,80,50,30,18,10,4,0      ;ms for SPD 1-9
;
; Stimulus lists (cell ids, end with 0FFFFH)
;   CHEMO: ADFL ADFR ASGR ASGL ASIL ASIR ASJR ASJL
CHEMO:  DW      0004H,0005H,002AH,0029H,002DH,002EH,0030H,002FH
        DW      0FFFFH
;   NOSE:  FLPR FLPL ASHL ASHR IL1VL IL1VR OLQDL OLQDR OLQVR OLQVL
NOSE:   DW      0070H,006FH,002BH,002CH,007FH,0080H,0096H,0097H
        DW      0099H,0098H,0FFFFH
;
; Muscle groups, as offsets into MCUR (cell id - 299)
;   neck: MxL05-08 / MxR05-08    body: MxL09-23 / MxR09-23
LNECKT: DB      5,6,7,8,54,55,56,57
RNECKT: DB      29,30,31,32,77,78,79,80
LBODYT: DB      9,10,11,12,13,14,15,16,17,18,19,20,21,22,23
        DB      58,59,60,61,62,63,64,65,66,67,68,69,70,71,72
RBODYT: DB      33,34,35,36,37,38,39,40,41,42,43,44,45,46,47
        DB      81,82,83,84,85,86,87,88,89,90,91,92,93,94,95
;
; Motor neurons: A-type DA1-9 VA1-12, B-type DB1-7 VB1-11
AMOTT:  DW      0056H,0057H,0058H,0059H,005AH,005BH,005CH,005DH
        DW      005EH,0101H,0105H,0106H,0107H,0108H,0109H,010AH
        DW      010BH,010CH,0102H,0103H,0104H
BMOTT:  DW      005FH,0060H,0061H,0062H,0063H,0064H,0065H,010DH
        DW      0110H,0111H,0112H,0113H,0114H,0115H,0116H,0117H
        DW      010EH,010FH
;
; NEURAL ROM - the connectome, word for word from
; nanotode source/neural_rom.c.  Word 0 = neuron count,
; words 1..300 = start of each neuron synapse list,
; then synapses: low byte = id bit 8 + 7-bit weight,
; high byte = low 8 bits of target cell id.
;
ROM:    DW      012BH,012DH,0140H,0151H,016EH,0182H,018AH,0198H
        DW      01AAH,01BAH,01BEH,01C2H,01D1H,01DEH,01EFH,0201H
        DW      0212H,021FH,0228H,0235H,023EH,0246H,0255H,0264H
        DW      026AH,0276H,027DH,0280H,0286H,0299H,02A3H,02A9H
        DW      02B4H,02BDH,02C9H,02D0H,02D9H,02E3H,02EBH,02F1H
        DW      02F8H,0301H,030CH,0311H,0316H,0326H,0337H,0341H
        DW      0349H,034EH,0352H,0358H,0361H,0369H,0372H,03A5H
        DW      03DEH,0408H,0430H,0447H,0463H,0478H,0490H,04A1H
        DW      04B0H,04C3H,04D5H,04E5H,04F6H,0502H,051EH,0531H
        DW      0542H,0553H,055CH,0569H,0572H,057EH,0587H,058EH
        DW      0599H,05A1H,05A9H,05B4H,05C6H,05DBH,05E9H,05F9H
        DW      0603H,0615H,0622H,0631H,063DH,064CH,0653H,065BH
        DW      066BH,067FH,0690H,06A4H,06B2H,06BBH,06C4H,06D1H
        DW      06DEH,06E9H,06F1H,06FAH,0703H,070DH,0732H,073DH
        DW      0751H,075EH,076DH,077FH,0799H,079EH,07A3H,07A6H
        DW      07A9H,07ACH,07B0H,07B5H,07BCH,07C9H,07D1H,07DFH
        DW      07F0H,07F8H,0801H,0809H,0812H,081FH,082CH,0837H
        DW      0841H,084BH,0855H,0859H,085FH,0866H,0872H,087FH
        DW      0888H,088EH,0896H,089CH,08A6H,08B0H,08C0H,08D0H
        DW      08D8H,08E3H,08F0H,08FCH,0902H,0907H,090FH,0917H
        DW      0921H,092AH,0930H,093BH,0943H,094AH,094EH,095BH
        DW      095DH,095FH,0967H,0989H,09AFH,09B5H,09BCH,09C4H
        DW      09D9H,09F1H,0A05H,0A1BH,0A22H,0A33H,0A4DH,0A5DH
        DW      0A62H,0A67H,0A76H,0A88H,0AA0H,0AB8H,0AC7H,0AD1H
        DW      0AE0H,0AE9H,0AF7H,0B0EH,0B1EH,0B37H,0B4BH,0B64H
        DW      0B67H,0B6AH,0B79H,0B91H,0B9EH,0BB0H,0BBBH,0BC8H
        DW      0BDAH,0BE7H,0BF8H,0C0EH,0C19H,0C1FH,0C23H,0C30H
        DW      0C3AH,0C3DH,0C57H,0C6CH,0C72H,0C79H,0C7FH,0C87H
        DW      0C91H,0C97H,0C9BH,0C9EH,0CA1H,0CABH,0CB8H,0CB9H
        DW      0CBAH,0CBBH,0CBCH,0CBEH,0CC1H,0CC6H,0CCAH,0CD6H
        DW      0CE3H,0CEEH,0CF9H,0D0BH,0D18H,0D28H,0D35H,0D3BH
        DW      0D44H,0D4CH,0D55H,0D5FH,0D6DH,0D76H,0D82H,0D8AH
        DW      0D92H,0D9FH,0DAAH,0DB2H,0DB8H,0DC2H,0DD8H,0DE3H
        DW      0DF2H,0DFFH,0E0AH,0E14H,0E22H,0E34H,0E44H,0E59H
        DW      0E65H,0E71H,0E87H,0E93H,0E9EH,0EA8H,0EB6H,0EBCH
        DW      0ECAH,0ED9H,0EE8H,0EF8H,0F0EH,0F15H,0F1FH,0F20H
        DW      0F2DH,0F36H,0F3DH,0F45H,0F51H,0F5BH,0F64H,0F6CH
        DW      0F74H,0F7FH,0F86H,0F8AH,0F90H,2B01H,3807H,0D02H
        DW      3B01H,3A02H,7001H,4305H,0101H,3602H,0F402H,0BD01H
        DW      0B201H,0401H,0BC01H,0C403H,3901H,0C601H,0C01H,3704H
        DW      3805H,0D01H,0C505H,3B01H,0CB01H,0BC01H,0501H,0C701H
        DW      3501H,0F302H,0001H,4203H,3902H,0B301H,0C01H,2C01H
        DW      3701H,0EA01H,9401H,0CA01H,4501H,0CE02H,0EE01H,7D01H
        DW      0CB01H,0DA01H,0301H,3603H,3081H,3502H,0001H,0C302H
        DW      0BF01H,5201H,0F901H,1001H,0E601H,6F01H,3B01H,0C105H
        DW      0D801H,8301H,4601H,5001H,0C203H,0B801H,0B401H,0C301H
        DW      0C107H,3A02H,7001H,4301H,0101H,3601H,1601H,0DF01H
        DW      3C01H,3505H,4401H,6F01H,0CF02H,0202H,9502H,4501H
        DW      0C204H,5301H,3305H,140CH,0C101H,9801H,0C802H,0EF02H
        DW      0001H,0B80FH,0B910H,1301H,0C803H,0101H,0B01H,4B01H
        DW      0EE01H,0B101H,0F002H,0FC01H,0C203H,1508H,2C01H,3404H
        DW      2B02H,0D01H,3A04H,2803H,0D801H,3603H,4A02H,1602H
        DW      3502H,0A06H,4303H,4201H,9801H,3901H,0C601H,0C07H
        DW      0701H,3702H,3802H,0D0AH,0601H,4D03H,3A02H,2801H
        DW      0B0AH,3602H,0A901H,0BD01H,0BC01H,4301H,3905H,9501H
        DW      2C03H,3701H,0C01H,1207H,1101H,0901H,0801H,0D01H
        DW      130DH,2801H,2B01H,4D01H,2D02H,1401H,7101H,2803H
        DW      0D801H,0B01H,2901H,0E02H,0001H,0BF01H,3103H,0C0AH
        DW      4801H,4901H,0D0EH,0C002H,2801H,0101H,4D03H,0501H
        DW      2A01H,0A01H,2E02H,1501H,0702H,4C01H,0B501H,0C50DH
        DW      0801H,0DD02H,0BB04H,6E01H,0C402H,3502H,0F204H,0DC02H
        DW      6F01H,2801H,0C203H,0BF01H,0CA01H,1201H,3705H,0C501H
        DW      3803H,0C103H,0B501H,3B01H,0CB01H,3601H,0C901H,6E02H
        DW      0F103H,0C410H,0D83H,0F301H,0DC01H,0BA04H,0901H,5F01H
        DW      0B801H,3802H,3D04H,3A01H,1701H,0EF01H,0EA01H,4201H
        DW      2902H,4002H,0B201H,4101H,0A05H,3901H,3C01H,3102H
        DW      0BF01H,3E01H,9701H,0AF01H,3D01H,7101H,3A01H,3203H
        DW      0B05H,0C001H,2A02H,0D901H,3002H,7202H,3E01H,0BB02H
        DW      1102H,0905H,2A01H,0BA01H,2703H,0201H,4E03H,3401H
        DW      4F03H,3301H,2801H,0804H,0901H,2901H,0BA02H,0A02H
        DW      2701H,1002H,0BE01H,0C02H,3401H,1301H,140DH,4D01H
        DW      0BA04H,4C01H,0C401H,7201H,0B807H,4803H,4901H,0B906H
        DW      7101H,0C501H,0BB02H,0501H,1508H,1201H,2B01H,0D08H
        DW      0C101H,1081H,0B808H,6C01H,2901H,0EF07H,0C404H,0ED09H
        DW      0A03H,2701H,3C05H,1502H,0C02H,4901H,0D01H,1402H
        DW      0C504H,3B04H,0B01H,6C01H,0B907H,0EE05H,2A01H,0F201H
        DW      0F003H,3C01H,0C08H,2C01H,3B02H,0CF01H,3C01H,3501H
        DW      0201H,0BE01H,5203H,0B401H,0AA01H,3B01H,5006H,0D801H
        DW      3A01H,0CD01H,4701H,5402H,0E301H,0A902H,0AA03H,5501H
        DW      0E501H,5105H,4701H,0CC01H,5301H,0F301H,0EE02H,0DE03H
        DW      0301H,0DF02H,0ED02H,0F301H,0F201H,0DB01H,4F02H,3804H
        DW      0B901H,0AA02H,0C102H,3A01H,4501H,3603H,0B007H,0B109H
        DW      3501H,4402H,0FB01H,4201H,0C201H,3901H,0B803H,4E02H
        DW      3703H,3383H,1E85H,2381H,3602H,3083H,3503H,4883H
        DW      5602H,0681H,4B84H,3F82H,3E83H,5782H,3601H,3501H
        DW      5683H,4181H,4281H,4081H,2282H,4381H,9B02H,9A01H
        DW      5B81H,5881H,5981H,5A81H,3382H,238AH,6601H,3283H
        DW      4A83H,0782H,5701H,5F01H,4B83H,3483H,248FH,2381H
        DW      6601H,3601H,3583H,3502H,4D83H,5701H,5801H,0882H
        DW      4C83H,258BH,2201H,5801H,3782H,3682H,4E83H,4F82H
        DW      2689H,6701H,3983H,3601H,3682H,5183H,3501H,4E82H
        DW      0A81H,3801H,5182H,3883H,3982H,3601H,0B81H,278DH
        DW      5A02H,3501H,5083H,3802H,3B83H,3605H,3882H,3506H
        DW      5383H,5082H,3702H,3D83H,3A82H,3603H,5282H,3504H
        DW      5583H,3F83H,3C82H,3601H,3504H,6D07H,5482H,5783H
        DW      0D02H,1306H,4D01H,0B901H,0501H,0A03H,0C07H,120DH
        DW      4C04H,4901H,0D0AH,130EH,0801H,0B03H,4D01H,0A01H
        DW      0902H,0C02H,1202H,4C01H,1401H,0C03H,0A09H,1101H
        DW      3101H,1001H,0D02H,0B0AH,1501H,1301H,1401H,3A02H
        DW      0B804H,0D801H,0BC02H,0C601H,0403H,3502H,0001H,0A07H
        DW      3902H,0C401H,3101H,0C05H,2C01H,3706H,2B01H,3803H
        DW      0D03H,3A01H,3201H,0BD02H,0102H,0B0AH,3605H,0B902H
        DW      0502H,0B101H,0D902H,3C03H,3905H,1501H,7201H,1401H
        DW      2801H,4D01H,0BA01H,1202H,0A02H,3102H,0C01H,2E01H
        DW      4C01H,4D01H,0D01H,2D01H,0B02H,0A01H,2702H,2C01H
        DW      4C01H,3001H,3104H,7201H,7101H,0B20EH,7201H,0B30DH
        DW      2F01H,3204H,0B205H,3201H,0D801H,0E02H,0A0BH,0C02H
        DW      4901H,0C001H,5501H,0B0BH,0F01H,0D901H,3101H,2C01H
        DW      0B304H,1101H,3B03H,3A01H,3503H,4A01H,0BA09H,0B805H
        DW      3401H,3301H,0B906H,1301H,4B01H,0BB0DH,3601H,3C04H
        DW      0FC01H,1001H,6F01H,4202H,0AA05H,0A90AH,6302H,0386H
        DW      0482H,6403H,0C503H,0C87H,0285H,3605H,0B001H,0E201H
        DW      0B8AH,0081H,1E04H,1D02H,0584H,0682H,0183H,0986H
        DW      0A82H,0E004H,0885H,2002H,1F01H,1C03H,2408H,2301H
        DW      2203H,2101H,2608H,2505H,5907H,5A07H,5B0BH,5C02H
        DW      5602H,5702H,5806H,5D04H,5E03H,3801H,0E401H,4001H
        DW      0FD01H,0782H,3901H,1785H,8701H,9C01H,0AA05H,0582H
        DW      6101H,0A907H,6302H,9D01H,0481H,6405H,0388H,0B8CH
        DW      0C501H,0301H,0284H,0FF01H,0E201H,0E103H,3505H,0C86H
        DW      1E06H,1D01H,3C02H,0685H,0983H,0A84H,0E001H,0883H
        DW      2001H,1F02H,1C02H,2405H,2302H,2201H,2101H,2605H
        DW      2506H,0FE01H,5906H,5A05H,5B0BH,5C03H,5606H,5702H
        DW      5803H,0C402H,5D08H,5E02H,2282H,8803H,3B02H,0C101H
        DW      3A02H,0783H,3901H,1784H,8701H,3701H,6C01H,6101H
        DW      6301H,6201H,6502H,6402H,3B01H,1B01H,0281H,0BB01H
        DW      3607H,3507H,1A81H,0BA01H,1D01H,3C02H,0BE01H,0A81H
        DW      2001H,2402H,2301H,2201H,2101H,2601H,0581H,3803H
        DW      0AF01H,0E401H,0F82H,3A02H,0EB01H,0E82H,4601H,1083H
        DW      0D81H,1582H,1481H,1381H,1281H,3901H,1781H,1687H
        DW      6C01H,5F03H,6101H,7201H,6301H,6201H,6501H,6401H
        DW      6001H,0F81H,0E81H,6601H,0BB01H,3607H,0B81H,3506H
        DW      0C81H,0BA01H,1D01H,0BE02H,0781H,2001H,1C01H,2402H
        DW      2301H,2201H,2101H,5A01H,1F81H,2481H,0EB01H,1181H
        DW      1081H,1582H,1482H,1281H,1786H,1683H,0AE02H,3703H
        DW      6F01H,0A901H,0102H,3613H,0E201H,0E101H,350DH,1E02H
        DW      1D01H,0E001H,0881H,1C01H,2201H,2101H,7001H,5901H
        DW      5A01H,5601H,5701H,5804H,5D01H,4702H,8701H,0601H
        DW      4202H,6E01H,6201H,0381H,360FH,0E201H,0E103H,3510H
        DW      0002H,1D01H,0581H,0682H,0981H,0E001H,2201H,7001H
        DW      5901H,5A02H,5602H,5701H,5801H,5D01H,5E01H,0A801H
        DW      3902H,8702H,3701H,1C01H,2381H,0AA01H,0C503H,0E107H
        DW      0D101H,3607H,2481H,0D501H,0E203H,5901H,0C402H,350CH
        DW      5605H,5701H,5803H,3C01H,0683H,0185H,0E006H,0B501H
        DW      0D101H,0D001H,6101H,3B01H,3610H,0E203H,0E103H,3507H
        DW      0581H,0682H,0181H,0E002H,0881H,2001H,1F02H,1C03H
        DW      0C502H,0D501H,5605H,5703H,5801H,0C403H,3A01H,0781H
        DW      3802H,7101H,6881H,6781H,4301H,0B301H,0B201H,4002H
        DW      9D01H,4601H,0D81H,4103H,4201H,3F01H,0AE02H,3E17H
        DW      3701H,3805H,3D17H,2F01H,8182H,4301H,4002H,0B201H
        DW      4101H,1B81H,6A82H,4201H,3101H,7201H,2081H,3701H
        DW      3802H,0AF01H,3D01H,0B101H,0B501H,3B01H,3A01H,0B301H
        DW      3603H,0C001H,4601H,9E02H,4201H,3C01H,0BF01H,0A901H
        DW      5D01H,0381H,3701H,1E81H,3801H,3D02H,0F002H,0C501H
        DW      0B201H,0A101H,0C803H,4B01H,0EE01H,0503H,0B102H,4101H
        DW      4203H,3901H,0B302H,3E03H,3701H,3801H,0601H,0C101H
        DW      3A01H,4304H,1B02H,0C804H,4001H,0B003H,3E01H,0EF01H
        DW      3D03H,0ED01H,0AE01H,0702H,3702H,3804H,0AF01H,0A901H
        DW      0AA03H,3B01H,3A02H,4304H,0C001H,3601H,4002H,0A502H
        DW      3502H,0C901H,3901H,7201H,3E01H,3701H,3801H,0AA04H
        DW      3A03H,0B301H,3601H,0E101H,3501H,4204H,3C03H,3901H
        DW      0A902H,3703H,9C03H,4502H,6C01H,0EE01H,0ED01H,9D01H
        DW      0B502H,0301H,1B02H,0D84H,0B001H,0B101H,0D701H,3C01H
        DW      0AD01H,0C501H,0F201H,0C402H,3B02H,0C101H,0DD01H,0E81H
        DW      0BD01H,4701H,0BC01H,0F001H,0E801H,3701H,0B201H,0EE02H
        DW      0F202H,0C502H,6681H,0CF01H,1B01H,0D601H,0B006H,0C201H
        DW      5001H,0BC01H,0ED01H,4402H,0F001H,0201H,0DC01H,0C402H
        DW      0F101H,0E17CH,7DFBH,0E27DH,3B7FH,0B67FH,667FH,6B7EH
        DW      6E09H,6D01H,0B17FH,66FBH,577FH,727FH,0AD01H,3E7FH
        DW      0E07BH,21FCH,3806H,0B403H,0AA05H,0301H,1701H,4301H
        DW      5102H,5003H,5601H,1801H,0EB01H,0182H,3902H,0BE01H
        DW      0A904H,0AE01H,3706H,4901H,140AH,0805H,2901H,4A01H
        DW      0001H,0A01H,2704H,1201H,1302H,0B01H,0C002H,2802H
        DW      2701H,4B01H,0503H,0C802H,0907H,0C201H,1507H,4801H
        DW      3401H,3301H,0D01H,1409H,0D801H,4B01H,0409H,0ED01H
        DW      0B803H,3701H,3802H,0B901H,0C802H,0BC01H,0504H,4A01H
        DW      2A01H,0D901H,0F001H,1504H,2C02H,3401H,0D01H,4D01H
        DW      0B803H,0B04H,3501H,0A02H,2701H,0C01H,120AH,0D04H
        DW      1309H,0B01H,2A01H,4C05H,2701H,1204H,4F01H,0B905H
        DW      0C101H,3B01H,0C801H,0BB07H,3601H,0C201H,0BA01H,3C04H
        DW      0C01H,0C105H,3B02H,0C801H,3501H,0BA04H,0B805H,1201H
        DW      4E01H,0AF7EH,717FH,437FH,0F57FH,407FH,0DC7FH,027DH
        DW      0AE7EH,0AF7FH,0A97FH,037FH,407FH,357DH,0F67FH,187FH
        DW      427EH,0E37FH,727CH,0AE7EH,7B04H,0FD02H,0EE01H,9402H
        DW      0F904H,0D804H,0F502H,0BD02H,0C901H,0D003H,0C602H,0BC01H
        DW      0E601H,0BA02H,0C301H,3C05H,0DB04H,9606H,9705H,0DA04H
        DW      0EE01H,3B06H,0D102H,7E01H,0BB01H,0BD03H,0C901H,0E501H
        DW      5101H,0BC04H,0D901H,0F601H,0C301H,0CC01H,0FA02H,9508H
        DW      0DB01H,0FE01H,7C05H,0601H,9404H,0E701H,9806H,0BD04H
        DW      0C601H,5F81H,0BC07H,0DA01H,0CC04H,0C301H,7F02H,3C03H
        DW      0F702H,0F801H,0CD02H,3B05H,7781H,8001H,0BD02H,8602H
        DW      0C701H,0BC02H,2A01H,0C301H,9903H,0E802H,9507H,0CA01H
        DW      0DB02H,3388H,1E91H,2381H,6604H,3606H,0E203H,5901H
        DW      0E102H,3502H,4B88H,2001H,1F01H,2485H,0182H,3482H
        DW      6601H,3602H,0E101H,3282H,4A82H,3502H,3381H,4D82H
        DW      238BH,3582H,1E82H,4B82H,4C82H,3485H,2499H,2586H
        DW      2101H,6701H,3602H,3785H,3585H,5902H,4D85H,4F85H
        DW      6101H,4C85H,268FH,258CH,1481H,6701H,3985H,3602H
        DW      3784H,3684H,5185H,3503H,4E84H,5601H,5801H,6101H
        DW      4F84H,2681H,2302H,2790H,3605H,3984H,3885H,5184H
        DW      3501H,5085H,6201H,0781H,0882H,2683H,2584H,2783H
        DW      3602H,3984H,3884H,3784H,3686H,5184H,350AH,5384H
        DW      4E84H,5084H,3B84H,4F84H,3D84H,3C84H,3A84H,5484H
        DW      5284H,3502H,5584H,3F84H,3E84H,3C84H,5784H,3601H
        DW      5484H,5684H,5E01H,4184H,4284H,4084H,2281H,4384H
        DW      3E84H,5684H,6B01H,9A01H,0A201H,5B84H,0BE01H,5D01H
        DW      5884H,5984H,5A84H,2001H,1F01H,0D01H,238FH,1E95H
        DW      3803H,660AH,6C01H,1C01H,3281H,1181H,4A81H,3381H
        DW      0C901H,1281H,2481H,0BE01H,6001H,6201H,4B81H,3801H
        DW      2497H,2681H,258EH,3483H,6702H,4F83H,3783H,3683H
        DW      3583H,0D82H,4E83H,4D83H,5805H,5F01H,6106H,4C83H
        DW      3801H,269AH,2589H,2201H,2101H,680AH,6704H,3983H
        DW      3884H,3783H,3683H,2787H,5901H,5183H,4E83H,5084H
        DW      4F83H,6006H,6201H,3701H,3801H,1081H,6803H,3B82H
        DW      3982H,3882H,278DH,5182H,5382H,5082H,1281H,5F01H
        DW      6101H,3701H,3801H,3D82H,3C82H,3A82H,3602H,5282H
        DW      5482H,5582H,3701H,3801H,3F82H,3E82H,3C82H,5782H
        DW      5482H,3503H,5682H,3702H,4182H,3801H,4082H,4382H
        DW      3E82H,4282H,2282H,5B82H,5A82H,5682H,5882H,5982H
        DW      3702H,33FCH,3801H,2382H,34FBH,6701H,32FCH,4AFCH
        DW      4DFCH,577EH,35FCH,1E84H,4BFCH,4CFBH,34FCH,24FFH
        DW      2582H,6802H,6601H,4FFCH,37FCH,36FBH,4EFBH,587FH
        DW      4CFCH,6702H,39FBH,38FAH,36FBH,6901H,51FBH,4EFBH
        DW      50FAH,6801H,3BFBH,3AFBH,38FBH,52FBH,53FBH,50FBH
        DW      2981H,1A81H,3FFBH,3DFBH,3CFBH,1F81H,2AFFH,54FBH
        DW      16FFH,57FBH,55FBH,41FBH,42FBH,40FBH,3EFBH,43FBH
        DW      5BFBH,56FBH,58FBH,59FBH,5AFBH,9C7DH,0AA7FH,0C87DH
        DW      0EE7EH,0ED7DH,5F01H,617EH,607FH,637FH,627FH,657FH
        DW      647EH,0A97DH,3B77H,1B7CH,367FH,357DH,04FFH,3C7BH
        DW      0E07FH,337FH,147DH,0C57FH,0DE7FH,0DF7FH,05FFH,0B402H
        DW      347FH,3801H,0B97FH,0FFEH,0DD7FH,0EF7DH,0DFFH,0F07EH
        DW      0B87FH,377FH,0A27FH,2607H,6B7DH,6E7DH,467BH,0C81H
        DW      0B07FH,2BFBH,1781H,5D7EH,9A7FH,1E85H,0B10DH,0D7DH
        DW      0B57FH,0C17BH,0C81H,457FH,0BB7FH,3679H,0D67EH,0B002H
        DW      4609H,357BH,0D77CH,447EH,0BA7FH,0C27BH,0C7FH,1F84H
        DW      377FH,3805H,0D02H,0302H,3A0DH,7002H,6C01H,3611H
        DW      350EH,0C301H,0202H,3906H,0C01H,3704H,3801H,0D01H
        DW      3B04H,0301H,3A01H,4301H,3605H,0D81H,350CH,6F02H
        DW      6C01H,3C02H,390AH,0A902H,3705H,2B01H,0E102H,3D06H
        DW      1402H,3A02H,4B02H,0C402H,4A01H,8C87H,0A01H,4201H
        DW      3001H,3101H,1501H,7203H,0BF03H,2C02H,1C83H,0D01H
        DW      7101H,0C01H,0C004H,0E201H,1983H,1A81H,0981H,0E001H
        DW      1401H,2201H,5A01H,5B01H,8C86H,4201H,1501H,2B02H
        DW      0AF01H,3D01H,2582H,3A01H,5101H,4601H,4A01H,0D901H
        DW      0B301H,0C701H,7701H,0C601H,7901H,7401H,0C701H,7301H
        DW      7701H,7901H,0C601H,7301H,8902H,7401H,7301H,8902H
        DW      7401H,8A01H,8902H,8B01H,7902H,7605H,7505H,8902H
        DW      8F01H,7303H,8901H,5C82H,7402H,9302H,7602H,8F02H
        DW      8E01H,7502H,9202H,7701H,0B401H,9401H,0CD01H,2C81H
        DW      2D81H,2F82H,0D501H,0C602H,0D004H,0FD01H,7D01H,0C301H
        DW      7C01H,7B01H,7E01H,0D105H,0D501H,0C705H,4583H,4484H
        DW      9501H,7B01H,0CF03H,2C83H,0D401H,2E83H,0CC05H,3084H
        DW      5F83H,0D004H,5D83H,7F01H,3C02H,0D102H,0CE01H,0DA01H
        DW      0CD02H,3B01H,0FC02H,8001H,0CE04H,0D104H,7483H,7683H
        DW      0CC03H,0D001H,0D302H,4683H,4483H,3C01H,0CF02H,7C01H
        DW      8001H,0FF01H,0C604H,5E84H,5D85H,7D01H,0CC05H,0D201H
        DW      0CD0AH,7E01H,7485H,7585H,0C706H,8401H,8601H,7F01H
        DW      0D401H,3301H,7B07H,0D403H,0F503H,0C60AH,0D304H,0BA01H
        DW      9602H,0D402H,0BD01H,0D501H,0C70BH,0D302H,0F603H,5301H
        DW      0D201H,7C07H,3B01H,9808H,0D402H,0D502H,0BC01H,7D01H
        DW      0FB02H,0C307H,0CE03H,0202H,0CF01H,0D801H,9605H,9702H
        DW      0FA01H,0301H,8001H,7E01H,0CE01H,0D501H,0D302H,0C306H
        DW      9907H,0FC01H,0D901H,9501H,4F01H,0F703H,9801H,0D404H
        DW      8301H,0D501H,0C60BH,0D301H,0C302H,7F07H,0B801H,0B902H
        DW      8006H,0D402H,0FC01H,0D503H,0C70FH,0D303H,0C303H,9901H
        DW      0F804H,0A401H,3A02H,0B601H,3606H,3505H,0B401H,0A001H
        DW      4201H,3904H,0AE01H,0B401H,0AA03H,3A03H,4301H,0B601H
        DW      3607H,0A801H,3503H,3901H,0A501H,7602H,7502H,7701H
        DW      7801H,7702H,5C82H,8B01H,7403H,8F01H,7303H,7702H
        DW      5C82H,8D01H,7403H,8F01H,7303H,8C01H,8D01H,9303H
        DW      5C81H,7903H,7802H,7A01H,7304H,9001H,8901H,9202H
        DW      7404H,9101H,9001H,9303H,5C81H,7702H,7903H,7806H
        DW      7A01H,7304H,8C01H,8901H,9202H,7404H,9101H,8F01H
        DW      9301H,7701H,790DH,8B01H,7A02H,8A01H,8E06H,9201H
        DW      8F04H,7903H,8B02H,7A01H,8A02H,8901H,7601H,8B02H
        DW      7403H,8A02H,7303H,8901H,7501H,7701H,7701H,8B02H
        DW      7403H,8A02H,7303H,8901H,8D01H,7606H,7902H,7803H
        DW      7402H,7301H,8C01H,7506H,7A02H,7702H,8D01H,7606H
        DW      7902H,7803H,7402H,7302H,8C01H,7506H,7A02H,7702H
        DW      5203H,0FD01H,0C101H,7B01H,5404H,0F103H,0F404H,0CC07H
        DW      0D001H,0F204H,0D302H,0BA08H,7F02H,3C15H,9502H,0CE02H
        DW      0F304H,9402H,3B10H,5506H,0D402H,0BB0AH,0D103H,0F403H
        DW      0CD0AH,8401H,0F201H,8001H,0C201H,5301H,0CE03H,7C02H
        DW      5201H,0C101H,0CD04H,0F901H,0EB03H,0BD01H,0D001H,0BA02H
        DW      0D101H,0BB02H,0BD01H,0CC03H,0BC01H,0C301H,0EC02H,0C201H
        DW      0FA01H,0DB01H,5302H,0601H,0C101H,0F901H,5401H,0D104H
        DW      0C601H,8501H,0BC01H,0BA01H,0C301H,7F01H,0CC01H,0E903H
        DW      0EA04H,0CD01H,5501H,0D401H,0BB01H,0BD01H,0C702H,0D004H
        DW      0C302H,8001H,0C201H,0FA01H,0AF01H,4082H,6B01H,1E01H
        DW      5E01H,2283H,7281H,2282H,0BE02H,1E02H,8881H,0B402H
        DW      0AA01H,2081H,6C18H,0C81H,4406H,0AD02H,9D03H,9C03H
        DW      0AA01H,2A81H,6C23H,0B81H,4410H,0A901H,0AD01H,0B202H
        DW      3D03H,3A01H,0A105H,6C02H,4001H,9F05H,4101H,0A005H
        DW      3F05H,0B202H,4101H,0A105H,6C01H,0B003H,9E06H,0A001H
        DW      3F03H,5D01H,0A103H,3606H,3509H,3901H,0A90DH,0481H
        DW      3D01H,0AA03H,3A01H,3607H,4001H,3507H,0A003H,3901H
        DW      0A906H,5D01H,0482H,0A401H,6C06H,3501H,0482H,0A301H
        DW      0A902H,5E07H,8701H,8801H,0AA08H,0A201H,6C08H,4101H
        DW      5E02H,0481H,0A201H,0A901H,7101H,8701H,8801H,9C02H
        DW      2301H,3A04H,6C05H,3601H,0A902H,3504H,0B402H,3901H
        DW      7201H,9D03H,0AA01H,0DC05H,0EF06H,0DD04H,0F006H,8801H
        DW      3A06H,360BH,0B004H,3508H,3907H,3F01H,0AE01H,0AA05H
        DW      6C04H,6104H,6003H,6302H,6203H,6503H,6402H,3B02H
        DW      0E82H,3604H,0C902H,3502H,3C01H,0BE05H,1C01H,4301H
        DW      5A01H,5B01H,5701H,4203H,380CH,0A401H,0F81H,3A02H
        DW      0EB02H,1181H,1482H,1381H,1281H,3905H,1782H,1681H
        DW      3705H,9C01H,0A301H,6103H,6001H,6301H,6204H,6501H
        DW      6402H,0A905H,3B01H,1B01H,3607H,0B82H,3507H,0C81H
        DW      3C01H,0BE05H,1F01H,1283H,0E81H,0B401H,6F01H,4203H
        DW      0B701H,5E01H,8801H,3806H,3A01H,0AB01H,0B602H,4601H
        DW      1583H,1482H,0EC02H,3905H,1681H,0A501H,3708H,0AA06H
        DW      3606H,6A01H,3506H,0A901H,1F81H,0AA0AH,3609H,0AB01H
        DW      6C03H,3506H,0C81H,0A90DH,9C07H,6C03H,4601H,4701H
        DW      0B401H,440BH,0A902H,9D08H,3802H,0AF05H,6583H,0B501H
        DW      3B01H,3A03H,4305H,6602H,0B601H,0A901H,0A801H,5102H
        DW      4602H,5001H,3502H,4205H,3903H,3F01H,0BF01H,3E01H
        DW      0B301H,2781H,0A901H,7201H,0B502H,3B03H,6801H,6982H
        DW      1981H,1A81H,4301H,4204H,2181H,3802H,3502H,2881H
        DW      3A01H,0B602H,5102H,4602H,5001H,0A802H,6881H,0AE01H
        DW      3701H,3806H,2481H,0AA03H,0A804H,0C102H,1B07H,4506H
        DW      3A02H,3601H,9F03H,6E02H,0B101H,3501H,4101H,0001H
        DW      0B501H,3C01H,4401H,2282H,3705H,0AA07H,6E0DH,4401H
        DW      0A904H,1B09H,6701H,3602H,0B001H,3501H,0C501H,3805H
        DW      0B902H,2681H,2581H,4003H,0501H,4604H,0D901H,0C201H
        DW      3704H,2C01H,0B301H,7102H,2F01H,0D801H,0001H,0A03H
        DW      3105H,0B302H,1E81H,4902H,3D01H,0B501H,3204H,2801H
        DW      0101H,0B07H,0B202H,0C001H,6E01H,4601H,6601H,7201H
        DW      0AE01H,3E01H,3701H,7B01H,9C01H,0AA01H,4203H,6C02H
        DW      0C603H,0C703H,4401H,6101H,6001H,9D01H,7C01H,0001H
        DW      4302H,0E001H,0F501H,2301H,8001H,7F01H,5E01H,8801H
        DW      3804H,1701H,0A502H,8701H,3704H,0D501H,0D04H,0C102H
        DW      4507H,0BB01H,0D602H,6E02H,0EE01H,4602H,0D703H,4407H
        DW      0B001H,0C301H,0C203H,0C02H,0BA01H,0B701H,0B502H,0AA02H
        DW      0481H,4201H,0B501H,3601H,0AA01H,0481H,3A01H,0B97FH
        DW      0CF7AH,0CD79H,0CA7EH,547FH,0D175H,0F178H,0F475H,0D077H
        DW      0F276H,0F37AH,0CB7CH,0CC74H,0CE7AH,0E57EH,0F479H,0CF78H
        DW      0E77FH,0CD75H,557FH,7E7FH,0CE7DH,0D176H,0E67FH,0F179H
        DW      0D074H,0F279H,0F373H,0CA7FH,0CC76H,0B87CH,0DD7FH,0E57FH
        DW      0D02H,9801H,0F402H,0ED01H,0E901H,0B501H,3B01H,0BB03H
        DW      0E501H,3501H,0BA01H,3C05H,9602H,3301H,4F01H,3801H
        DW      0E701H,0C101H,3A01H,0EB01H,0F101H,0EC01H,0B803H,3701H
        DW      0EA01H,0EE01H,0F302H,9901H,0C01H,9702H,0B501H,3B03H
        DW      0BB01H,3602H,0E601H,0BA03H,0C301H,3C01H,0C201H,1501H
        DW      3801H,0B902H,0F101H,0F201H,0EC01H,0E801H,4E01H,3701H
        DW      2B02H,0F203H,0C503H,4B01H,0101H,3606H,0F103H,0F401H
        DW      3505H,0D701H,4401H,0CB01H,0C401H,0ED02H,4501H,0F401H
        DW      0F302H,0101H,3605H,0EE01H,0F104H,3505H,0F203H,4401H
        DW      2C02H,1F7FH,40FEH,26FFH,9B02H,3802H,687DH,677CH
        DW      667CH,39FFH,1601H,5B7DH,5F01H,5E01H,22FFH,3701H
        DW      1E81H,3801H,1702H,4302H,0B003H,4101H,0C404H,3F01H
        DW      370AH,7201H,3811H,3D01H,0AA01H,0C504H,4302H,0A901H
        DW      4001H,0B104H,0C701H,4201H,3F01H,2C02H,3701H,0D03H
        DW      9401H,9801H,4502H,6E01H,0FF01H,4401H,1901H,3B01H
        DW      1B02H,0C802H,0D601H,0BA01H,3C01H,0DB03H,9601H,1E82H
        DW      0FD01H,0D301H,1501H,4F01H,1081H,0C203H,9701H,0DA04H
        DW      0C103H,1B01H,4501H,0BB01H,0C801H,0FE01H,0081H,4404H
        DW      9901H,3C02H,9501H,0C03H,4E01H,1A01H,5501H,5401H
        DW      0C605H,0C703H,9906H,9702H,0BB04H,0081H,0BA05H,9801H
        DW      3401H,9602H,5201H,1404H,0D402H,0D501H,6F01H,1504H
        DW      5301H,4F01H,0B908H,8302H,0501H,8401H,0B80BH,3803H
        DW      0D01H,0F301H,3B02H,0D701H,7882H,0DD01H,3602H,0C901H
        DW      0DE03H,0DF02H,3501H,4882H,0F205H,0BA01H,0CE01H,3C03H
        DW      0CF01H,1201H,3702H,1301H,0CF01H,0D601H,4401H,0CE03H
        DW      0C04H,3B03H,0101H,0BB01H,3601H,3081H,3281H,3503H
        DW      0D701H,6381H,6181H,3C02H,0DE03H,0DF03H,4201H,3805H
        DW      0F102H,0F204H,0C901H,3702H,9701H,0D201H,9601H,9701H
        DW      0D201H,9601H,4F01H,3301H,0B901H,1403H,7101H,0C101H
        DW      6C02H,0FC01H,4B01H,0B001H,0FB05H,0901H,1505H,0B805H
        DW      4E01H,0D01H,0CF7CH,457CH,0CE7EH,0F47FH,0C47FH,0F301H
        DW      447FH,547EH,5F01H,957FH,3B79H,0BB7BH,00FFH,0BA7DH
        DW      557FH,3C79H,0C57CH,4201H,0CC7FH,537FH,0F101H,467EH
        DW      0F27EH,0B97FH,7BFEH,78FFH,79FFH,0CE7EH,0B87FH,0F27FH
        DW      0F301H,0CB02H,0E87EH,0E402H,0C01H,0DD7DH,0F402H,0D01H
        DW      0CF7FH,0E77EH,77FFH,0CA02H,79FFH,0D17FH,0B97FH,0D57FH
        DW      0F17EH,0E402H,62FFH,61FFH,0CC7FH,0DC7EH,64FFH,0B87EH
        DW      9801H,0CE01H,0D107H,7481H,0D001H,0F101H,4781H,4581H
        DW      4681H,4481H,4B82H,0FD01H,2C81H,2D81H,2E82H,2F81H
        DW      7481H,7581H,4781H,0F201H,0D00CH,9901H,0D101H,0DD01H
        DW      0B903H,7A81H,0CF03H,0CD01H,7882H,0D401H,2E81H,3082H
        DW      7481H,0CC01H,0D001H,5D81H,4681H,4481H,9502H,0D601H
        DW      7681H,0B804H,0B907H,0C502H,2E81H,0D101H,3081H,0C901H
        DW      5F81H,4881H,4401H,6181H,0CC01H,0B803H,0CE01H,7B81H
        DW      0CD06H,7781H,7881H,7981H,0CE01H,0D101H,7481H,7581H
        DW      7681H,0CC01H,0F301H,0DE01H,6081H,4481H,3C01H,9601H
        DW      0EA01H,0CF01H,0F401H,0D001H,9701H,3B01H,2C81H,5E81H
        DW      5F81H,5D81H,6281H,6081H,6181H,3C01H,6481H,0CD01H
        DW      0DF01H,0CC04H,7B81H,7781H,7981H,0EC01H,0D502H,77FEH
        DW      0BB7FH,75FEH,0C601H,5EFEH,0C701H,62FEH,0BA7FH,60FEH
        DW      7F01H,0C101H,74FDH,0D501H,76FDH,46FDH,44FDH,2CFBH
        DW      2EFBH,5DFBH,0D501H,7B01H,3B01H,2DFFH,2FFFH,31FFH
        DW      47FFH,0F27FH,45FFH,3C01H,0D301H,0D202H,0D401H,7C01H
        DW      0B501H,0CF03H,4504H,7481H,7681H,4404H,4681H,0FA01H
        DW      0C201H,0D901H,4503H,4403H,0CE02H,0D01H,0601H,0CF03H
        DW      0EF01H,0D003H,0FB01H,0CE01H,1901H,0DA03H,3B02H,3082H
        DW      3501H,0001H,6182H,3101H,0BE01H,0DB01H,5201H,2B01H
        DW      3802H,0E701H,1701H,0EB02H,8301H,4A01H,0EC01H,3801H
        DW      7A81H,0CF02H,3201H,4B01H,0101H,4881H,3601H,0F01H
        DW      0C801H,8401H,0FC01H,7881H,4201H,3C03H,3901H,0D105H
        DW      0CE04H,0DB01H,2C01H,1A01H,0CF01H,0D803H,4482H,7482H
        DW      4683H,0EC01H,2C82H,0D801H,2E82H,3082H,5D82H,0D901H
        DW      0D401H,0C506H,3506H,0ED01H,0D901H,0C403H,0C01H,0C505H
        DW      0D01H,9401H,0CD01H,0D801H,3603H,0D601H,0C404H,1901H
        DW      0C50CH,0D001H,3511H,0D702H,0F208H,0F003H,0C402H,9501H
        DW      0C01H,0C502H,360DH,0D101H,0EF02H,0F106H,0C405H,0583H
        DW      0682H,3504H,0781H,3603H,5602H,5701H,3501H,3601H
        DW      5603H,0D01H,0E401H,3B01H,1701H,0BD01H,3603H,0C903H
        DW      0D601H,3501H,6F01H,3804H,0601H,0EB01H,0BD01H,0CB02H
        DW      6C03H,3502H,0DA02H,0CA02H,0E301H,0C02H,0DB01H,3706H
        DW      0BA01H,0BB01H,0BA01H,0BB01H,0EB01H,0BA01H,0E01H,0BB01H
        DW      0EC01H,3801H,0E901H,0E401H,0BA01H,3701H,0EA01H,0BB01H
        DW      0DA01H,0BA01H,0DF01H,4501H,3601H,4983H,4782H,4401H
        DW      4682H,4482H,4582H,0DC01H,0D203H,0BA01H,1901H,0BB01H
        DW      4502H,2E81H,2F81H,4781H,3182H,3501H,4401H,0DE03H
        DW      0D204H,2D81H,4B81H,0DF02H,0A601H,0D505H,5E81H,5F81H
        DW      5D81H,6281H,6081H,6181H,0DC03H,6481H,7781H,0DD04H
        DW      4501H,7A81H,7481H,7581H,7681H,4401H,0D503H,0DE03H
        DW      7981H,3381H,5E81H,0B901H,0BB01H,2F81H,0C901H,3181H
        DW      0F402H,4981H,4A81H,4781H,4881H,4581H,4681H,6081H
        DW      0CC01H,0B801H,0BA01H,3381H,1E81H,0B901H,0CD01H,0BB01H
        DW      2F81H,3081H,3181H,0C901H,4981H,4781H,7581H,0B802H
        DW      0F401H,0B908H,0B401H,0CD01H,7781H,0CA01H,7981H,0BB02H
        DW      0C901H,7581H,7681H,5F81H,0D001H,0F204H,6281H,0B803H
        DW      0B905H,7A81H,0D101H,0F102H,5E81H,5F81H,0D81H,0F301H
        DW      0BA02H,6081H,0CB02H,0CC01H,0B807H,7B02H,2D82H,2E82H
        DW      2F82H,0C603H,0D301H,0D401H,0D101H,0FE01H,0C703H,4582H
        DW      4683H,4483H,0D201H,7C01H,0D401H,0D502H,0C603H,5E82H
        DW      5F83H,5D82H,0D301H,6082H,7782H,7E01H,7482H,7582H
        DW      7682H,0C703H,0D001H,0D502H,0D402H,5201H,0E701H,0CD01H
        DW      9801H,0BD01H,0EE01H,7D01H,0FB02H,3701H,9601H,3801H
        DW      0FC06H,9701H,0CF01H,0101H,0CE01H,0BD01H,0D601H,8401H
        DW      9901H,0E802H,0ED01H,7E03H,5301H,2B01H,3305H,0C103H
        DW      3B04H,4301H,0D802H,0BC01H,0B808H,3701H,3802H,0B903H
        DW      0E801H,0C703H,0CF01H,0C202H,8401H,0D901H,9901H,3C02H
        DW      3404H,3701H,0C101H,0CD04H,0D006H,0F101H,3501H,0F201H
        DW      0BA01H,3C02H,3B02H,3601H,0BB01H,0CC03H,0F104H,0C201H
        DW      3C02H,0D105H,3801H,0C101H,0D102H,0EC01H,3601H,0C901H
        DW      0F404H,0CC04H,0BA02H,0C301H,7F01H,3C05H,0B801H,0EA01H
        DW      0B901H,0CD06H,3B06H,8001H,0BB01H,0D004H,3501H,0F303H
        DW      0EB01H,0C201H,1E82H,7B83H,6609H,7A83H,3503H,6383H
        DW      5702H,6483H,8485H,8585H,3601H,3501H,6D85H,6E85H
        DW      0AF02H,8785H,0E81H,8685H,3607H,6B0AH,7085H,3501H
        DW      6F85H,2184H,0AA03H,0A902H,0381H,6504H,0F81H,3601H
        DW      6B02H,1E02H,7185H,7285H,7385H,0A201H,0A301H,5D03H
        DW      5E05H,228BH,2183H,8B85H,8985H,8A85H,8885H,8702H
        DW      1E82H,7D85H,660DH,7A85H,0D82H,6685H,3504H,2388H
        DW      6385H,0682H,0E003H,7F85H,1C01H,7D85H,7C85H,670BH
        DW      6612H,3602H,2483H,6685H,3501H,6885H,0781H,2383H
        DW      6585H,0E002H,1F02H,7E86H,2583H,1182H,7F86H,6715H
        DW      3603H,6786H,5A01H,3501H,6886H,3901H,0E001H,2002H
        DW      7E85H,2682H,8185H,680DH,6705H,3603H,6785H,5A02H
        DW      3505H,6A85H,8085H,2681H,8185H,6818H,2782H,3602H
        DW      6985H,3506H,6A85H,1382H,8084H,8C84H,8284H,2201H
        DW      6803H,3604H,6984H,690CH,1181H,2889H,3502H,6B84H
        DW      6C84H,8384H,3801H,2301H,8286H,2985H,3604H,0B81H
        DW      6915H,2885H,350AH,0C81H,6B86H,1481H,6C86H,0AA02H
        DW      1783H,1683H,9D01H,8386H,3801H,1686H,0AA01H,8285H
        DW      2A8AH,8585H,6E01H,6D01H,2881H,3501H,6B85H,6A0FH
        DW      6E85H,1784H,6903H,0B501H,1E83H,0D01H,0183H,7B81H
        DW      6601H,7A81H,6C01H,0D602H,0F401H,1084H,2381H,4404H
        DW      6381H,0681H,0C402H,0DC09H,6481H,6002H,0DD02H,0E001H
        DW      3701H,3801H,2182H,0B501H,8785H,8685H,6B09H,7085H
        DW      4401H,6F85H,0A901H,2081H,3702H,3801H,8B85H,8985H
        DW      8A85H,8885H,6B07H,0AA01H,7185H,7285H,7385H,0481H
        DW      3702H,6201H,7F84H,7D84H,6701H,6614H,1981H,6384H
        DW      0581H,6584H,3801H,2483H,2389H,7C84H,0C101H,7A84H
        DW      1181H,6684H,0D84H,6884H,1582H,1381H,3703H,3801H
        DW      7E86H,7F86H,6725H,8186H,6786H,1081H,6886H,6A86H
        DW      5F01H,0A81H,0781H,3801H,7E85H,8185H,6810H,6706H
        DW      6785H,6A85H,1381H,5F01H,6201H,3701H,8086H,8186H
        DW      681BH,2787H,1081H,6986H,1481H,6A86H,1281H,3701H
        DW      3802H,8C86H,8386H,8286H,2781H,691EH,5901H,2888H
        DW      0B81H,6B86H,1381H,6C86H,1581H,3701H,3802H,8285H
        DW      6902H,1082H,6B85H,3702H,3803H,8485H,8785H,2A8AH
        DW      8585H,6A1EH,0B83H,0C89H,6D85H,7085H,6E85H,1783H
        DW      1F81H,3707H,3806H,1683H,8486H,8786H,3604H,0B83H
        DW      6A08H,6D01H,3505H,0C84H,6D86H,7086H,0A902H,1F85H
        DW      3701H,1E81H,2481H,8C86H,2685H,0B502H,2781H,6806H
        DW      6706H,6607H,6E01H,4602H,1986H,1A82H,2381H,2582H
        DW      1E82H,8C8AH,2685H,0AA01H,2781H,6809H,6704H,6606H
        DW      6E01H,1886H,1A84H,0B502H,2585H,2382H,6201H,0B301H
        DW      6E01H,7201H,6805H,6704H,6602H,690CH,0B101H,1882H
        DW      1982H,1B81H,1C82H,2481H,2381H,1E81H,0AF01H,8C8BH
        DW      2684H,2582H,2885H,2784H,4601H,0B304H,8C87H,4101H
        DW      1881H,1A84H,1C81H,3E01H,3701H,8C82H,7101H,0F903H
        DW      6E02H,1A82H,3D01H,1B81H,9501H,3E01H,0B501H,8C81H
        DW      2387H,7BFDH,0C102H,78FDH,6604H,6E05H,1881H,0F201H
        DW      61FDH,0581H,0BF01H,64FDH,01FEH,3801H,84FAH,87FAH
        DW      2A85H,6E04H,6A7FH,6DFAH,70FAH,17FEH,87FAH,0EFFH
        DW      86FAH,367EH,70FAH,6FFAH,03FFH,89FDH,0FFFH,0EFFH
        DW      86FDH,6FFDH,71FDH,03FDH,04FEH,8BFAH,0A97FH,89FAH
        DW      8AFAH,88FAH,367EH,0B002H,71FAH,72FAH,73FAH,04FFH
        DW      0AA7FH,1E87H,1C01H,7DFBH,10FDH,6602H,7AFBH,2482H
        DW      66FBH,63FBH,05FAH,7FFBH,2382H,7CFBH,0B001H,10FEH
        DW      68FAH,06FEH,65FBH,2581H,0B101H,7EFAH,2681H,7FFAH
        DW      6702H,2481H,67FAH,68FAH,2581H,81F3H,2782H,367FH
        DW      0B101H,6AF3H,12FEH,08FEH,80FBH,2682H,83FBH,2881H
        DW      81FBH,69FBH,357FH,6AFBH,13FEH,6CFBH,09FFH,8CFBH
        DW      83FBH,82FBH,2781H,0C81H,6BFBH,6CFBH,0BFCH,6BF4H
        DW      82F4H,697FH,84F9H,85F9H,1F85H,6DF9H,6EF9H,9D01H
;
;--------------------------------------------------------------
; Variables (cleared at start, not stored in the .COM file)
;--------------------------------------------------------------
DSTART  EQU     $
CUR:    DS      512     ;current neuron state (299 used)
NXT:    DS      512     ;next state  = CUR+512
META:   DS      512     ;idle count + fired flag = CUR+1024
        DS      ((($+255) AND 0FF00H)-$)       ;page-align muscles
MNXT:   DS      2*NMUS  ;muscle state, 16-bit
MHI     EQU     MNXT SHR 8      ;records above this page are muscles
PTAB:   DS      2*NEUR  ;start of each neuron's synapse records
CTAB:   DS      NEUR    ;synapse count per neuron
DPTR:   DS      2
FPTR:   DS      2       ;end of fired list
FLIST:  DS      2*NEUR  ;META addresses fired last tick
DEC:    DS      3*3683  ;decoded synapses: addr lo, addr hi+sign, weight  
GRID:   DS      1920    ;80x24 rock map
TRX:    DS      HIST    ;trail x  (TRY = TRX+HIST)
TRY:    DS      HIST    
NI:     DS      2       
TICK:   DS      2       
LTOT:   DS      2       
RTOT:   DS      2       
EMA:    DS      2       
DIST:   DS      2       
SEED:   DS      2       
ANG:    DS      1       ;heading 0-255, 0 = east
OCT:    DS      1       
REV:    DS      1       
TOUCH:  DS      1       
POKE:   DS      1       
SENSE:  DS      1       
HD:     DS      1       
VALID:  DS      1       
HX:     DS      1       
HY:     DS      1       
NX:     DS      1       
NY:     DS      1       
NBLK:   DS      1       
OTX:    DS      1       
OTY:    DS      1       
SPD:    DS      1       
PAUSED: DS      1       
ATTR:   DS      1       
ROCKS:  DS      1       
RX:     DS      1       
RY:     DS      1       
RW:     DS      1       
RH:     DS      1       
DEND    EQU     $
        DS      128
STACK   EQU     $
        END     100H
