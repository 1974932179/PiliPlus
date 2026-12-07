# Source and local changes

Adapted from [lemonteaau/PiliPlus](https://github.com/lemonteaau/PiliPlus/tree/34980a14569d376dbc7158bea7d26b086eba5a3d/lib/services/thread_ripper)
(commit `34980a14569d376dbc7158bea7d26b086eba5a3d`, under the repository's GPL-3.0 terms, see the root LICENSE).
The upstream download algorithms derive from [Bilibili-thread-ripper](https://github.com/MrTangLuyao/Bilibili-thread-ripper); its MIT notice is preserved in LICENSE-MIT.txt.

Local changes: use only exact signed HTTPS sources for the selected track,
verify redirect destinations, standard TLS and cross-route identity (only
matching strong ETag and total length; never infer identity from a shared
initialization segment, size or Last-Modified across origins), limit
concurrency and prefetch, stop on service denial, and keep notifications
free of media or account identifiers. Synthetic tests use literal loopback
destinations, independently of the production trust policy.

2026-11-22: the community candidate makes the Android integration opt-in,
retains direct playback when disabled, and applies it only to the exact,
permitted representations returned for ordinary on-demand video.
