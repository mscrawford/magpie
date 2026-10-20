# ---- LINEAGE / STATUS -------------------------------------------------------
# The config of arm FSTL10 (written 2026-10-20):
#     THIS FILE -> fst_levers_v9_config.R -> v8 -> v7 -> v6 -> v2 -> fst_levers_config.R
# See RIKEN/04-fst-levers/LINEAGE.md for which arm is current.
# -----------------------------------------------------------------------------
# fst_levers ARM 10 = ARM 9 with ONE change: the peatland module is switched off
# (cfg$gms$peatland = "off") in every run, the baseline included.
#
# WHY
# ---
# An independent audit of 2026-10-20 (RIKEN results/2026-10_1p5C_4factor_21run/
# audit_peatland_2026-10-20.md) found module 58 (v2) faulty: its reduction rule
# removes drained peat in proportion to ALL peat of a cluster and is not bounded
# by the drained peat there (a regression with PR #714). Under the protection
# lever's semi-natural rule its balance slack, priced at 1e6 USD per ha, steers
# land in every protection-on run; a penalty of 1 instead lets the model relabel
# peat in every run. Mike, 2026-10-20: "I think running with peatland off is a
# better approach for now." The maintainer's fix is not a priority for him.
#
# WHAT CHANGES
# ------------
# peatland = "off" (the module's own realization: no peatland, peat emissions
# zero) is set on the BASE config through fstLeversBaseOverrides, so it reaches
# the baseline and every cell and no scenario block can undo it. Land-use change
# CO2 then excludes peatland emissions. Everything else is FSTL9's, switch for
# switch.
#
# WHICH RUNS
# ----------
# 17, all new: BAU10_TCendo (its tau path is the pin of every TCbau run) and the 8
# cube cells with endogenous and with pinned tau. The partner runs with the SSP3 /
# SSP1 interest rates are left out (Mike, 2026-10-20: "remove the interest rate
# simulations from the analysis for now, and just keep a standard interest rate").
# No run of an earlier arm can be reused: every run carries the peatland module.
#
# FSTL10_BAU_ONLY=1 restricts the arm to BAU10 alone.

source(Sys.getenv("FST_LEVERS_V9_CONFIG", "scripts/start/projects/fst_levers_v9_config.R"))

# The base overrides of the v2 layer (the Japan exemption of the dedicated
# bioenergy channel) stay; the peatland switch is added after them.
.fstl9_base_overrides <- fstLeversBaseOverrides
fstLeversBaseOverrides <- function(cfg) {
  cfg <- .fstl9_base_overrides(cfg)
  stopifnot(identical(cfg$gms$peatland, "v2"))   # the default it replaces, so a renamed realization fails here
  cfg$gms$peatland <- "off"
  cfg
}
# No scenario block may carry the key, or it would override the base setting.
stopifnot(!any(vapply(c(.bau8, .fstl9), function(b) "peatland" %in% names(b), logical(1))))

.bau10  <- stats::setNames(list(.bau8[[1]]), "BAU10")
.fstl10 <- stats::setNames(.fstl9, sub("^FSTL9_", "FSTL10_", names(.fstl9)))
stopifnot(length(.fstl10) == 8L)

FST_LEVERS_BAU             <- "BAU10"
FST_LEVERS_SCENARIOS       <- c(.bau10, .fstl10)
FST_LEVERS_TCBAU_SCENARIOS <- names(.fstl10)

if (nzchar(Sys.getenv("FSTL10_BAU_ONLY"))) {
  FST_LEVERS_SCENARIOS       <- .bau10
  FST_LEVERS_TCBAU_SCENARIOS <- character(0)
}

FSTL2_DESIGN <- do.call(rbind, lapply(
  names(.fstl10),
  function(scen) {
    d <- parseCellName(sub("^FSTL[0-9]+_", "", scen))
    d$scenario <- scen
    d
  }))

assertNoDuplicateSwitches()
