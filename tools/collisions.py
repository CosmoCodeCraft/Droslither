"""Describe the last second, without inferring a causal diagnosis from counts."""
import sys
from lab_report import mode, trials

def inspect(r):
    evidence = r['analysis']
    rows = evidence["recent"]
    if not rows or rows[-1]["ms"] != r["elapsedMs"]:
        raise ValueError("Truncated replay")
    c = r["config"]
    counts = dict(no_input=0, below_gate=0, low_measured=0, low_outputs=0,
                  small_decode=0, filtered=0, motor_delay=0, moving=0, unresolved=0)
    for x in rows:
        # The categories are observations at the same tick, not synaptic latencies.
        # A rate can persist after release. A delayed movement can predate a stimulus.
        if max(x["requestedHz"][1]) <= 0:
            counts["no_input"] += 1
        elif max(x["appliedHz"][1]) <= 0:
            counts["below_gate"] += 1
        elif max(x["measuredHz"][1]) < 1:
            counts["low_measured"] += 1
        elif max(x["turnHz"]+x["escapeHz"]) < 1:
            counts["low_outputs"] += 1
        elif abs(x["beforeMotorFilter"]) < 0.16:
            counts["small_decode"] += 1
        elif abs(x["steering"]) < 0.16:
            counts["filtered"] += 1
        elif "executed" not in x:
            counts["motor_delay"] += 1
        elif abs(x["headingAfter"]-x["headingBefore"]) > 0.001:
            counts["moving"] += 1
        else:
            counts["unresolved"] += 1
    print(c["seed"],mode(c),c["scene"],"-" if c["mirror"] else "+",r["elapsedMs"],
          "zeroDelayHit",evidence["zeroDelayHit"], "doubleLimitHit",evidence["doubleTurnLimitHit"],
          {k:v for k,v in counts.items() if v})
for filename in sys.argv[1:]:
    for summary,_ in trials(filename):
        if 'analysis' in summary:
            inspect(summary)
