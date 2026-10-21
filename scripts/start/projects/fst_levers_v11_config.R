# ---- LINEAGE / STATUS -------------------------------------------------------
# The config of arm FSTL11 (written 2026-10-21):
#     THIS FILE -> fst_levers_v9_config.R -> v8 -> v7 -> v6 -> v2 -> fst_levers_config.R
# (a sibling of fst_levers_v10_config.R, which switches the peatland module off)
# See RIKEN/04-fst-levers/LINEAGE.md for which arm is current.
# -----------------------------------------------------------------------------
# fst_levers ARM 11 = ARM 9 with ONE change: the peatland module (v2) runs with a
# BOUNDED reduction rule, s58_scaling_red_manland = 1, in every run, the baseline
# included.
#
# WHY
# ---
# The audit of 2026-10-20 found module 58 (v2) faulty: on a gross reduction of a
# managed land type it removes drained peat in proportion to ALL peat of the
# cluster (PR #714), which is not bounded by the drained peat there; the overshoot
# lands in a balance term priced at 1e6 USD per ha and steers land in every
# protection-on run. FSTL10 switched the module off, losing peat emissions. The
# switch s58_scaling_red_manland = 1 (model commit a613c3169, branch
# experiment/peat-red-manland; default 0 = the model as before) divides by the
# managed land of the type instead (the factor before #714), so the reduction
# cannot exceed the drained peat there is. Two test runs of 2026-10-21
# (DIAG9_*_peatB) used no balance term in any step and removed the 2030 artefact.
# Mike, 2026-10-21: "Okay, go ahead."
#
# WHAT CHANGES
# ------------
# s58_scaling_red_manland = 1, set on the BASE config through fstLeversBaseOverrides,
# so it reaches the baseline and every cell and no scenario block can undo it.
# Peatland stays v2, the penalty 1e6. Everything else is FSTL9's, switch for switch.
#
# WHICH RUNS
# ----------
# 17, all new: BAU11_TCendo (its tau path is the pin of every TCbau run) and the 8
# cube cells with endogenous and with pinned tau. No partner runs (as FSTL10).
#
# FSTL11_BAU_ONLY=1 restricts the arm to BAU11 alone.

source(Sys.getenv("FST_LEVERS_V9_CONFIG", "scripts/start/projects/fst_levers_v9_config.R"))

.fstl9_base_overrides <- fstLeversBaseOverrides
fstLeversBaseOverrides <- function(cfg) {
  cfg <- .fstl9_base_overrides(cfg)
  stopifnot(identical(cfg$gms$peatland, "v2"),
            # the checkout must carry the switch at its default, or this arm would run the old rule
            isTRUE(all.equal(as.numeric(cfg$gms$s58_scaling_red_manland), 0)))
  cfg$gms$s58_scaling_red_manland <- 1
  cfg
}
# No scenario block may carry the key, or it would override the base setting.
stopifnot(!any(vapply(c(.bau8, .fstl9), function(b) "s58_scaling_red_manland" %in% names(b), logical(1))))

.bau11  <- stats::setNames(list(.bau8[[1]]), "BAU11")
.fstl11 <- stats::setNames(.fstl9, sub("^FSTL9_", "FSTL11_", names(.fstl9)))
stopifnot(length(.fstl11) == 8L)

FST_LEVERS_BAU             <- "BAU11"
FST_LEVERS_SCENARIOS       <- c(.bau11, .fstl11)
FST_LEVERS_TCBAU_SCENARIOS <- names(.fstl11)

if (nzchar(Sys.getenv("FSTL11_BAU_ONLY"))) {
  FST_LEVERS_SCENARIOS       <- .bau11
  FST_LEVERS_TCBAU_SCENARIOS <- character(0)
}

FSTL2_DESIGN <- do.call(rbind, lapply(
  names(.fstl11),
  function(scen) {
    d <- parseCellName(sub("^FSTL[0-9]+_", "", scen))
    d$scenario <- scen
    d
  }))

assertNoDuplicateSwitches()
