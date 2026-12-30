// Selectable 1 ms profile. State and weights in mV. Input events arrive after
// integration. The two-tick delay is implemented by the dispatcher's ring.
inline bool integrate09(thread float &v, thread float &g, thread float &remaining,
                        float arrival, bool imposed, bool pulse, bool additive) {
    if (remaining > 0) {
        remaining -= 0.001f;
        return false;
    }
    float next = -52.f + (v + 52.f)*0.9512294245f + g*0.0441662238f;
    bool spike = imposed && !additive ? pulse : next > -45.f;
    g = spike ? 0.f : g*0.8187307531f + arrival;
    if (spike) {
        v = -52.f;
        // Intrinsic targets can spike again at t+2. Stimulated cells
        // have zero refractory period in the Shiu Poisson protocol.
        remaining = imposed ? 0.f : 0.001f;
    } else if (!imposed || additive) {
        v = next + (pulse ? 68.75f : 0.f);
    }
    return spike;
}
