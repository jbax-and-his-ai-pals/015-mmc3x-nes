"""Summarize a harness CSV.  Usage: python -I summarize.py file.csv [file2.csv ...]  (prints a markdown table row per file)"""
import csv, os, sys, statistics as st

def summarize(path):
    rows = list(csv.DictReader(open(path)))
    n = len(rows)
    col = lambda k: [int(r[k]) for r in rows]
    o = {'file': os.path.basename(path), 'frames': n}
    lag = col('lag')
    if 'gameplay' in rows[0]:           # mm2
        gp = col('gameplay')
        gframes = [i for i in range(n) if gp[i]]
        o['gameplay_frames'] = len(gframes)
        o['lag_frames'] = sum(lag[i] for i in gframes)
        o['lag_pct'] = round(100 * o['lag_frames'] / max(1, len(gframes)), 2)
        o['water_waits'] = sum(col('water_wait'))
        o['draw_max_frames'] = sum(1 for v in col('draw_max') if v)
        o['objs_visible_avg'] = round(st.mean(col('objs_visible')[i] for i in gframes), 2) if gframes else 0
        sel = gframes
    else:                                # z2
        ctx = col('ctx_0100')
        gframes = [i for i in range(n) if ctx[i] == 0xC0]
        o['gameplay_frames'] = len(gframes)                    # $0100 = $C0
        o['lag_frames'] = sum(lag[i] for i in gframes)
        o['lag_pct'] = round(100 * o['lag_frames'] / max(1, len(gframes)), 2)
        o['load_frames_0100_40'] = sum(1 for c in ctx if c == 0x40)
        o['lag_all'] = sum(lag)
        o['enemies_avg'] = round(st.mean(col('enemies')[i] for i in gframes), 2) if gframes else 0
        sel = gframes
    take = lambda k: [col(k)[i] for i in sel] or [0]
    nc = [v for v in take('nmi_cycles') if v]
    o['nmi_cycles_avg_max'] = f"{round(st.mean(nc)) if nc else 0}/{max(nc) if nc else 0}"
    o['spr_visible_avg'] = round(st.mean(take('oam_visible')), 1)
    o['max_per_line_max'] = max(take('max_per_line'))
    o['frames_with_over8'] = sum(1 for v in take('lines_over8') if v)
    o['over8_pct'] = round(100 * o['frames_with_over8'] / max(1, len(sel)), 1)
    o['dropped_sprites_avg'] = round(st.mean(take('dropped_sprites')), 2)
    o['dropped_sprites_max'] = max(take('dropped_sprites'))
    s0 = [v for v in take('s0_line') if v >= 0]
    o['s0_line'] = f"{min(s0)}-{max(s0)} (mode {st.mode(s0)})" if s0 else '-'
    return o

if __name__ == '__main__':
    for p in sys.argv[1:]:
        o = summarize(p)
        print(' | '.join(f'{k}={v}' for k, v in o.items()))
