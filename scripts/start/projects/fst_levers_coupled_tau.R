# |  (C) 2008-2025 Potsdam Institute for Climate Impact Research (PIK)
# |  authors, and contributors see CITATION.cff file. This file is part
# |  of MAgPIE and licensed under AGPL-3.0-or-later. Under Section 7 of
# |  AGPL-3.0, you are granted additional permissions described in the
# |  MAgPIE License Exception, version 1.0 (see LICENSE file).
# |  Contact: magpie@pik-potsdam.de

# ----------------------------------------------------------
# description: prepare a coupled REMIND-MAgPIE run with tau pinned to the coupled baseline (starts nothing)
# ----------------------------------------------------------
#
# The coupled counterpart of the _TCbau runs of fst_levers.R. MAgPIE's land-use
# intensity (tau) in the 1.5 C scenario follows the path of the finished coupled
# baseline (module 13 realization "exo") instead of being optimized.
#
# Run it in the REMIND folder, with MAgPIE in the subfolder "magpie":
#
#   Rscript magpie/scripts/start/projects/fst_levers_coupled_tau.R prepare [baseline]
#   Rscript magpie/scripts/start/projects/fst_levers_coupled_tau.R check
#
# prepare  needs a finished coupled run of M-SSP2-NPi and the two *_RIKEN_project.csv
#          scenario files. It writes the tau file of module 13 and two new scenario
#          files with the one scenario VLLO-SSP2-PkBudg650-TCbau. It starts no run; it
#          prints the commands. [baseline] is a folder name in output/; without it, the
#          newest finished baseline is used.
# check    compares tau in every finished MAgPIE run of that scenario with the baseline.
#          Run it after the first MAgPIE run, too: a lost pin shows there already.
#
# Every MAgPIE run of the coupled run reads the tau file again when it is prepared, and a
# restarted REMIND job begins again with the first one. So the file must stay unchanged
# until the REMIND run has finished. fst_levers.R, yield_gap.R and other scripts write the
# same file: do not start them in this MAgPIE folder before that.

BASELINE <- "M-SSP2-NPi"
POLICY   <- "VLLO-SSP2-PkBudg650"
PINNED   <- paste0(POLICY, "-TCbau")
TAU_FILE <- "magpie/modules/13_tc/input/f13_tau_scenario.csv"
RECORD   <- "config/RIKEN_pinned_baseline.txt"   # which baseline the pin was taken from
TAU_BACKUP <- paste0(TAU_FILE, ".before_pin")    # the tau file as it was before the first 'prepare'
TIMESTAMP <- "_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}\\.[0-9]{2}\\.[0-9]{2}"

configFile <- function(suffix, magpie = FALSE) {
  paste0("config/scenario_config_", if (magpie) "magpie_", "RIKEN_", suffix, ".csv")
}

# Finished REMIND run: GAMS completed normally and wrote its results
remindFinished <- function(folder) {
  log <- file.path(folder, "full.log")
  file.exists(file.path(folder, "fulldata.gdx")) && file.exists(log) &&
    any(grepl("*** Status: Normal completion", readLines(log, warn = FALSE), fixed = TRUE))
}

# Newest first: the folder names end with the date and time of the start
runFolders <- function(scenario) {
  dirs <- list.files("output", pattern = paste0("^C_", scenario, TIMESTAMP, "$"))
  sort(dirs, decreasing = TRUE)
}

# MAgPIE folders of one coupled run, ordered by iteration
magpieFolders <- function(run) {
  dirs <- list.files("magpie/output", full.names = TRUE)
  dirs <- dirs[startsWith(basename(dirs), paste0(run, "-mag-")) & grepl("-mag-[0-9]+$", dirs)]
  dirs[order(as.integer(sub(".*-mag-", "", dirs)))]
}

# Solver status of a MAgPIE run; complete means solved in every time step in years
modelstat <- function(gdx) gdx2::readGDX(gdx, "p80_modelstat", "o_modelstat", format = "first_found")
isComplete <- function(gdx, years) {
  status <- modelstat(gdx)
  setequal(magclass::getYears(status), years) && all(status %in% c(2, 7))
}

# Input data that MAgPIE will ask for in the pinned run: default.cfg plus the settings of
# the scenario row, applied in the order of REMIND's start.R
inputOfNewRun <- function(row) {
  env <- new.env()
  source("magpie/config/default.cfg", local = env)
  cfg <- env$cfg
  for (column in grep("scenario_config|magpie_scen", names(row), value = TRUE)) {
    file <- if (column == "magpie_scen") "config/scenario_config.csv" else column
    scenarios <- trimws(unlist(strsplit(row[[column]], ",|\\|")))
    scenarios <- scenarios[nzchar(scenarios)]
    if (length(scenarios) > 0) {
      cfg <- gms::setScenario(cfg, scenarios, scenario_config = file.path("magpie", file))
    }
  }
  cfg <- gms::setScenario(cfg, "coupling", scenario_config = "magpie/config/scenario_config.csv")
  switches <- row[startsWith(names(row), "cfg_mag$")]
  switches <- data.frame(unname(switches), row.names = sub("cfg_mag$", "", names(switches), fixed = TRUE))
  names(switches) <- PINNED
  cfg <- gms::setScenario(cfg, PINNED, scenario_config = switches)
  if (!identical(cfg$gms$tc, "exo")) stop("The pinned run would not use tc = exo.")
  if (!isFALSE(cfg$force_download)) stop("cfg$force_download is not FALSE: MAgPIE would replace the tau file.")
  unlist(cfg$input)
}

# Largest difference between the cluster tau of a run and the regional tau in pin
tauDifference <- function(gdx, pin) {
  tau <- gdx2::readGDX(gdx, "ov_tau", select = list(type = "level"))
  years <- magclass::getYears(tau)
  if (!setequal(years, magclass::getYears(pin))) {
    stop("The time steps of ", gdx, " are not those of the baseline.")
  }
  region <- sub("\\..*$", "", magclass::getItems(tau, dim = 1))
  types  <- magclass::getNames(pin)
  max(abs(as.array(tau)[, years, types] - as.array(pin)[region, years, types]))
}

readPin <- function(run) {
  folders <- magpieFolders(run)
  if (length(folders) == 0) stop("No MAgPIE run found for ", run, " in magpie/output.")
  gdx <- file.path(utils::tail(folders, 1), "fulldata.gdx")
  list(gdx = gdx, tau = extractTau(gdx))
}

prepare <- function(baseline = NULL) {
  # ---- the baseline ----
  if (is.null(baseline)) {
    runs <- runFolders(BASELINE)
    runs <- runs[vapply(file.path("output", runs), remindFinished, logical(1))]
    if (length(runs) == 0) stop("No finished coupled run of ", BASELINE, " found in output/.")
    baseline <- runs[1]
  } else {
    baseline <- basename(baseline)
    if (!baseline %in% runFolders(BASELINE)) stop("output/", baseline, " is not a coupled run of ", BASELINE, ".")
    if (!remindFinished(file.path("output", baseline))) stop("output/", baseline, " is not a finished run.")
  }
  message("Baseline: ", baseline)

  # ---- its tau: take it from the last MAgPIE run and check it before anything is written ----
  pin <- readPin(baseline)
  message("Tau from: ", pin$gdx)
  status <- modelstat(pin$gdx)
  if (!all(status %in% c(2, 7))) stop("The baseline's last MAgPIE run is not feasible in every time step.")
  if (any(status == 7)) warning("The baseline's MAgPIE run is feasible but not optimal in some time steps.")
  if (!setequal(magclass::getYears(status), magclass::getYears(pin$tau))) {
    stop("The baseline's tau does not cover all its time steps.")
  }
  if (!"y2150" %in% magclass::getYears(pin$tau)) stop("The baseline's tau ends before 2150.")
  if (anyNA(pin$tau) || any(pin$tau <= 0)) stop("The baseline's tau has missing or zero values.")
  # One tau per region only; crop area conservation would need a second path
  if (tauDifference(pin$gdx, pin$tau) > 1e-6) {
    stop("Tau differs within regions in the baseline (c13_croparea_consv). This script cannot pin it.")
  }

  # ---- the scenario files: one row each, copied from the project files ----
  readRow <- function(file) {
    if (!file.exists(file)) stop(file, " not found.")
    lines <- strsplit(paste0(readLines(file), ";END"), ";", fixed = TRUE)
    lines <- lapply(lines, function(x) x[-length(x)])
    row <- which(vapply(lines, `[`, character(1), 1) == POLICY)
    if (length(row) != 1) stop("Need exactly one row ", POLICY, " in ", file, ".")
    if (length(lines[[1]]) != length(lines[[row]])) stop("Header and row differ in length in ", file, ".")
    stats::setNames(replace(lines[[row]], 1, PINNED), lines[[1]])
  }
  writeRow <- function(row, file) {
    writeLines(c(paste(names(row), collapse = ";"), paste(row, collapse = ";")), file)
    message("Wrote ", file)
  }
  remind <- readRow(configFile("project"))
  magpie <- readRow(configFile("project", magpie = TRUE))
  refers <- grepl("^path_gdx", names(remind)) & remind == BASELINE
  if (!any(refers)) stop("The scenario ", POLICY, " does not refer to ", BASELINE, ".")
  remind[refers] <- file.path("output", baseline, "fulldata.gdx")
  magpie["cfg_mag$gms$tc"] <- "exo"
  remind["start"] <- "1"
  magpie["start"] <- "1"
  if ("continueFromHere" %in% names(magpie)) magpie["continueFromHere"] <- ""

  # ---- the input data: MAgPIE replaces the tau file if it has to download other data ----
  info <- readLines("magpie/input/info.txt", warn = FALSE)
  present <- trimws(sub("^Used data set:", "", grep("^Used data set:", info, value = TRUE)))
  ofBaseline <- unlist(gms::loadConfig(file.path(dirname(pin$gdx), "config.yml"))$input)
  if (!setequal(ofBaseline, present)) {
    stop("The input data in magpie/input are not those of the baseline.\nBaseline:\n  ",
         paste(sort(ofBaseline), collapse = "\n  "), "\nmagpie/input/info.txt:\n  ",
         paste(sort(present), collapse = "\n  "))
  }
  ofNewRun <- suppressMessages(inputOfNewRun(magpie))
  if (!setequal(ofNewRun, present)) {
    stop("The new run would download other input data and replace the tau file:\n  ",
         paste(setdiff(ofNewRun, present), collapse = "\n  "),
         "\nWas MAgPIE updated after the baseline? The pinned run needs the MAgPIE version of the baseline.")
  }
  if (!all(vapply(file.path("output", runFolders(PINNED)), remindFinished, logical(1)))) {
    warning("There is an unfinished run of ", PINNED, ". If it is still running, it will read the new tau file.")
  }

  # ---- write ----
  if (file.exists(TAU_FILE) && !file.exists(TAU_BACKUP) && !file.copy(TAU_FILE, TAU_BACKUP)) {
    stop("Could not save the present tau file as ", TAU_BACKUP, ".")
  }
  pinTauToBAU(pin$gdx, TAU_FILE)
  writeRow(remind, configFile("pinned"))
  writeRow(magpie, configFile("pinned", magpie = TRUE))
  writeLines(baseline, RECORD)

  start <- paste("config/", basename(configFile("pinned", magpie = TRUE)), sep = "")
  message("\nNo run was started. Test the setup:\n  Rscript start.R --test ", start,
          "\nStart the run:\n  Rscript start.R --slurmConfig=2 ", start,
          "\nCheck the pin after the first MAgPIE run, and again at the end:",
          "\n  Rscript magpie/scripts/start/projects/fst_levers_coupled_tau.R check",
          "\nDo not change ", TAU_FILE, " until the REMIND run has finished, and start no",
          "\nother script that writes it (for example fst_levers.R) in this MAgPIE folder.",
          "\nTo restore the file that was there before the first 'prepare':\n  cp ", TAU_BACKUP, " ", TAU_FILE,
          "\nCompare the pinned run only with a run of ", POLICY, " that used the same baseline.")
}

check <- function() {
  if (!file.exists(RECORD)) stop(RECORD, " not found. Run 'prepare' first.")
  pin <- readPin(readLines(RECORD))
  runs <- runFolders(PINNED)
  if (length(runs) == 0) stop("No run of ", PINNED, " found in output/.")
  folders <- magpieFolders(runs[1])
  folders <- folders[file.exists(file.path(folders, "fulldata.gdx"))]
  if (length(folders) == 0) stop("No MAgPIE run of ", runs[1], " has results yet.")
  complete <- vapply(file.path(folders, "fulldata.gdx"), isComplete, logical(1), years = magclass::getYears(pin$tau))
  if (any(!complete)) message("Not compared (still running, or not solved in every time step): ",
                              paste(basename(folders)[!complete], collapse = ", "))
  folders <- folders[complete]
  if (length(folders) == 0) stop("No MAgPIE run of ", runs[1], " is complete yet.")
  diffs <- vapply(file.path(folders, "fulldata.gdx"), tauDifference, numeric(1), pin = pin$tau)
  ok <- diffs < 1e-6
  message(paste0(ifelse(ok, "OK      ", "NOT OK  "), basename(folders),
                 "  largest difference in tau: ", signif(diffs, 2), collapse = "\n"))
  message("Compared ", length(folders), " MAgPIE run(s); a finished coupled run has 4 by default.")
  if (!all(ok)) stop("Tau is not the baseline's in ", sum(!ok), " MAgPIE run(s).")
}

if (!file.exists("start.R") || !file.exists("magpie/scripts/output/extra/pin_bau_tau.R")) {
  stop("Run this script in the REMIND folder that contains the folder 'magpie'.")
}
source("magpie/scripts/output/extra/pin_bau_tau.R")   # extractTau(), pinTauToBAU()

args <- commandArgs(trailingOnly = TRUE)
mode <- if (length(args) > 0) args[1] else ""
if (mode == "prepare" && length(args) <= 2) {
  prepare(if (length(args) == 2) args[2])
} else if (mode == "check" && length(args) == 1) {
  check()
} else {
  stop("Use 'prepare [baseline]' or 'check'. See the top of this script.")
}
