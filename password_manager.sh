#!/usr/bin/env bash

###########################################################
####               Linux Password Manager              ####
####              Written By Matt Chiswell             ####
####           https://github.com/MattChiswell         ####
###########################################################

#### SETUP ################################################

set -Eeuo pipefail
umask 077

BSHT_FLAG_DEBUG=0
BSHT_FLAG_NO_ROOT=1
BSHT_FLAG_LOG_SIMPLE=1
source "${BASH_TOOLS_ROOT}/bashtools.lib.sh"

#### VARIABLES ############################################

declare -A PM_CONF=()
declare -A PM_COLOURS=()
declare -A PM_CMD_USAGE=()
declare -a PM_GPG_RECIPIENTS=()

declare -r PM_VAR_EDITOR=${EDITOR:-vi}
declare -r PM_VAR_VERSION=1.0.1
declare -r PM_VAR_SCRIPT_NAME=${0##*/}
declare -r PM_VAR_SCRIPT_PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
declare -r PM_VAR_KEYCHAIN_ROOT_DIR=$HOME/.pm-keychain
declare -r PM_VAR_KEYCHAIN_DEFAULT_SUBDIR=default

declare -r PM_VAR_DEPS=(gpg)

#### HELPER FUNCTIONS #####################################

# --- FUNCTION: pm_usage --- #
pm_usage() {
  printf '\n'
  printf '%s\n' \
    "usage: $PM_VAR_SCRIPT_NAME <command> [command-options] [command-arguments]" \
    "" \
    "   ${PM_COLOURS[green]}commands:${PM_COLOURS[reset]}" \
    "" \
    "     ${PM_COLOURS[cyan]}add${PM_COLOURS[reset]} [-p,--print] [-g,--generate] [-f,--force] <password-name>" \
    "       add a new password, if print is set the password will not be masked as you type" \
    "       will prompt to overwrite existing unless force is set" \
    "       you can specify which keychain to add a password to like so 'keychain-name/pass-name'" \
    "       the given keychain must already exist" \
    "" \
    "     ${PM_COLOURS[cyan]}del${PM_COLOURS[reset]} [-r,--recursive] [-f,--force] <password-name|keychain-name>" \
    "       remove password-name from its keychain or remove all entries under keychain-name" \
    "       to remove all entries under keychain-name you must specify [-r,--recursive]" \
    "" \
    "     ${PM_COLOURS[cyan]}edit${PM_COLOURS[reset]} <password-name>" \
    "       edit existing password manually using a text-editor" \
    "" \
    "     ${PM_COLOURS[cyan]}gen${PM_COLOURS[reset]} [-l,--length=[num]] [-n,--no-symbols] [-p,--plain]" \
    "       generate a password and display it in the terminal" \
    "       optionally specifying the length [min:${PM_CONF[min_len]}; max:${PM_CONF[max_len]}]" \
    "       optionally specifying no-symbols to only include alpha-numeric chars" \
    "       optionally specifying plain output to remove all formatting, useful for script use" \
    "" \
    "     ${PM_COLOURS[cyan]}init${PM_COLOURS[reset]} [-p,--path=[dir]] <gpg-id>" \
    "       initialise a new keychain at the given path using gpg-id for encryption" \
    "" \
    "     ${PM_COLOURS[cyan]}list${PM_COLOURS[reset]} [keychain-name]" \
    "       list ALL passfiles or optionally only passfiles inside given keychain-name" \
    "       this command lists ONLY the keychain/passfiles, not their contents" \
    "" \
    "     ${PM_COLOURS[cyan]}show${PM_COLOURS[reset]} [-p,--plain] <password-name>" \
    "       show password for given name" \
    "       terminal output will automatically be cleared after a set delay (30s default)" \
    "" \
    "     ${PM_COLOURS[cyan]}help${PM_COLOURS[reset]}" \
    "       show this help text" \
    "" \
    "     ${PM_COLOURS[cyan]}version${PM_COLOURS[reset]}" \
    "       show version information"
  printf '\n'
  exit 1
}

# --- FUNCTION: pm_version_info --- #
pm_version_info() {
  printf '\n'
  printf '%s\n' \
    "   -------------------------------------" \
    "   --      Linux Password Manager     --" \
    "   --             ${PM_COLOURS[bold]}v${PM_VAR_VERSION}${PM_COLOURS[reset]}              --" \
    "   --          Matt Chiswell          --" \
    "   -- https://github.com/MattChiswell --" \
    "   -------------------------------------"
  printf '\n'
  exit 0
}

# --- FUNCTION: pm_check_dependencies --- #
pm_check_dependencies() {
  error::require "${PM_VAR_DEPS[@]}" || {
    error::die "cannot continue"
  }
}

# --- FUNCTION: pm_check_for_gnu_getopt --- #
pm_check_for_gnu_getopt() {
  if ! command -v getopt > /dev/null; then
    error::die "this script requires GNU getopt"
  fi
  getopt --test > /dev/null
  [[ $? -ne 4 ]] && error::die "this script requires GNU getopt"
}

# --- FUNCTION: pm_build_conf_array --- #
pm_build_conf_array() {
  PM_CONF[min_len]=12
  PM_CONF[max_len]=128
  PM_CONF[default_len]=24
  PM_CONF[clear_delay]=30
  declare -r PM_CONF
}

# --- FUNCTION: pm_build_colours_array --- #
pm_build_colours_array() {
  PM_COLOURS[bold]=$'\033[1;39;49m'
  PM_COLOURS[blue]=$'\033[1;38;5;87;49m'
  PM_COLOURS[cyan]=$'\033[1;36m'
  PM_COLOURS[green]=$'\033[1;38;5;34;49m'
  PM_COLOURS[reset]=$'\033[0m'
  declare -r PM_COLOURS
}

# --- FUNCTION: pm_build_cmd_usage_array --- #
pm_build_cmd_usage_array() {
  PM_CMD_USAGE[add]="usage: $PM_VAR_SCRIPT_NAME add [-p,--print] [-g,--generate] [-f,--force] <password-name>"
  PM_CMD_USAGE[del]="usage: $PM_VAR_SCRIPT_NAME del [-r,--recursive] [-f,--force] <password-name|keychain-name>"
  PM_CMD_USAGE[edit]="usage: $PM_VAR_SCRIPT_NAME edit <password-name>"
  PM_CMD_USAGE[gen]="usage: $PM_VAR_SCRIPT_NAME gen [-l,--length=[num]] [-n,--no-symbols] [-p,--plain]"
  PM_CMD_USAGE[init]="usage: $PM_VAR_SCRIPT_NAME init [-p,--path=[dir]] <gpg-id>"
  PM_CMD_USAGE[list]="usage: $PM_VAR_SCRIPT_NAME list [keychain-name]"
  PM_CMD_USAGE[show]="usage: $PM_VAR_SCRIPT_NAME show [-p,--plain] <password-name>"
  declare -r PM_CMD_USAGE
}

# --- FUNCTION: pm_cleanup_dirs [directory:str].. --- #
pm_cleanup_dirs() {
  local status=$?
  [[ $# -eq 0 ]] && return 0
  for dir in "$@"; do
    [[ -d $dir ]] || continue
    rm -r "$dir"
  done
  exit "$status"
}

# --- FUNCTION: pm_build_file_tree [directory:str] --- #
pm_build_file_tree() {
  local dir=${1:-.}
  if command -v tree > /dev/null 2>&1; then
    tree -N -C -l --noreport -I '.*' "$dir"
    return
  fi
  _walk_tree() {
    local path="$1"
    local indent="$2"
    for entry in "$path"/*; do
      [ -e "$entry" ] || continue
      name=${entry##*/}
      case "$name" in
        .* ) continue ;;
      esac
      printf '%s%s\n' "$indent" "$name"
      if [ -d "$entry" ]; then
        _walk_tree "$entry" "    $indent"
      fi
    done
  }
  _walk_tree "$dir" ""
}

# --- FUNCTION: pm_parse_keychain_passname [passname:str] --- #
pm_parse_keychain_passname() {
  local passfile=$PM_VAR_KEYCHAIN_ROOT_DIR
  if [[ ${1,,} =~ ^[a-z0-9\-]+/[a-z0-9\-]+$ ]]; then
    # keychain/passname
    passfile=${passfile}/${1}.gpg
  elif [[ ${1,,} =~ ^[a-z0-9\-]+$ ]]; then
    # passname
    passfile=${passfile}/${PM_VAR_KEYCHAIN_DEFAULT_SUBDIR}/${1}.gpg
  else
    # borken
    return 1
  fi
  printf '%s' "$passfile"
}

# --- FUNCTION: pm_validate_keychain [passname:str] [newfile:str<true|false>] --- #
pm_validate_keychain() {
  local fingerprint_file keychain_dir newfile passfile
  passfile=$1
  newfile=${2:-false}
  keychain_dir=${1%/*}
  fingerprint_file=${keychain_dir}/.init
  [[ -d $keychain_dir ]] || error::die "'$keychain_dir' does not exist"
  [[ -f $fingerprint_file && -s $fingerprint_file ]] || error::die "'$keychain_dir' has not been initialised"
  [[ $newfile == false ]] && {
    [[ -f $passfile ]] || error::die "'$passfile' does not exist"
  }
}

# --- FUNCTION: pm_get_gpg_recipients [dir:str] --- #
pm_get_gpg_recipients() {
  [[ $# -eq 0 ]] && return 1
  local line fingerprint_file
  fingerprint_file=${1}/.init
  while IFS= read -r line || [[ -n $line ]]; do
    PM_GPG_RECIPIENTS+=("-r $line")
  done < "$fingerprint_file"
}

# --- FUNCTION: pm_make_tempdir --- #
pm_make_tempdir() {
  [[ -v PM_VAR_TEMP_DIR && -n $PM_VAR_TEMP_DIR ]] && return 0
  local template="pass_mgr_edit.XXXXXXXXXX"
  if [[ -d /dev/shm && -w /dev/shm && -x /dev/shm ]]; then
    # safe(ish) temp storage [/dev/shm is normally a tmpfs mounted in RAM]
    PM_VAR_TEMP_DIR="$(mktemp -d "/dev/shm/${template}")"
    trap 'pm_cleanup_dirs "$PM_VAR_TEMP_DIR"' "${BSHT_VAR_TRAP_SIGNALS[@]}"
  else
    # unsafe temp storage, ask to confirm
    log::warn "/dev/shm was not found or is not accessible on your system"
    log::warn "decrypting passfiles onto disk presents a potential security risk"
    if general::ask_confirm "are you sure you wish to continue?"; then
      [[ -d /tmp ]] || error::die "failed to create temporary storage for decryption" ## needs fallback..
      PM_VAR_TEMP_DIR="$(mktemp -d "/tmp/${template}")"
      trap 'pm_cleanup_dirs "$PM_VAR_TEMP_DIR"' "${BSHT_VAR_TRAP_SIGNALS[@]}"
    else
      error::die "aborting"
    fi
  fi
}

#### COMMAND FUNCTIONS ####################################

# --- FUNCTION: pm_cmd_add [args:array] --- #
pm_cmd_add() {
  # shift index
  OPTIND=1; shift
  # initialise vars
  local force generate opts pass passfile passname print
  # set initial values
  force=false
  print=false
  generate=false
  opts=$(getopt --options fgp --long force,generate,print --name "$PM_VAR_SCRIPT_NAME" -- "$@")
  # evaluate
  eval set -- "$opts"
  # loop through given options
  while true; do
    case "$1" in
      -f | --force) force=true; shift ;;
      -g | --generate) generate=true; shift ;;
      -p | --print) print=true; shift ;;
      --) shift; break ;;
    esac
  done
  # ensure we have positional arg
  [[ $# -eq 1 && -n $1 ]] || {
    log::error "missing required argument <password-name>"
    error::die "${PM_CMD_USAGE[add]}"
  }
  # keychain/passname or just passname? [could move passname outside conditional]
  passname=$1
  passfile=$(pm_parse_keychain_passname "$1") || error::die "unable to parse keychain/passname"
  pm_validate_keychain "$passfile" true
  pm_get_gpg_recipients "${passfile%/*}"
  [[ -f $passfile && $force != true ]] && {
    error::die "'${passname}' already exists, use -f,--force to overwrite"
  }
  # info
  log::info "a new passfile will be created at '$passfile'"
  # generate or prompt for manual entry
  if $generate; then
    log::info "generating password"
    pass=$(pm_cmd_gen "" --no-symbols --plain)
  else
    local input_pass
    # prompt
    if $print; then
      read -r -p "$(general::format_prompt "Enter password for $passname")" input_pass || exit 1
      [[ -z $input_pass ]] && error::die "password cannot be blank"
      pass=$input_pass
    else
      local input_pass_confirm
      while true; do
        read -r -p "$(general::format_prompt "Enter password for $passname")" -s input_pass || exit 1
        printf '\n'
        read -r -p "$(general::format_prompt "Retype password for $passname")" -s input_pass_confirm || exit 1
        printf '\n'
        [[ -z $input_pass ]] && error::die "password cannot be blank"
        [[ $input_pass != "$input_pass_confirm" ]] && error::die "passwords do not match"
        pass=$input_pass
        break
      done
    fi
  fi
  # info
  log::info "encrypting"
  # encrypt in memory and output to disk
  printf '%s\n' "$pass" | gpg --yes -e "${PM_GPG_RECIPIENTS[@]}" -o "$passfile" > /dev/null 2>&1 || {
    error::die "failed to encrypt passname"
  }
  # info
  log::info "'${passname##*/}' was added to '${passname%/*}'"
}

# --- FUNCTION: pm_cmd_del [args:array] --- #
pm_cmd_del() {
  # shift options index
  OPTIND=1; shift
  # define vars
  local force keychain_dir opts passfile recursive
  # initial values
  force=false
  recursive=false
  # normalise given options and evaluate
  opts=$(getopt --options fr --long force,recursive --name "$PM_VAR_SCRIPT_NAME" -- "$@")
  eval set -- "$opts"
  # looop options
  while true; do
    case "$1" in
      -f | --force) force=true; shift ;;
      -r | --recursive) recursive=true; shift ;;
      --) shift; break ;;
    esac
  done
  # do we have positional?
  [[ $# -eq 1 && -n $1 ]] || {
    log::error "missing required argument <password-name|keychain-name>"
    error::die "${PM_CMD_USAGE[del]}"
  }
  # warning
  log::warn "please ensure you have a backup of your passfiles or you no longer need them"
  log::warn "removing a passfile/keychain is NOT reversible, the data CANNOT BE RECOVERED"
  # set some paths
  passname=${PM_VAR_KEYCHAIN_ROOT_DIR}/${1}
  # first check if we have a directory
  if [[ -d $passname ]]; then
    [[ $recursive != true ]] && {
      log::error "[-r,--recursive] option MUST be set to remove directory"
      error::die "${PM_CMD_USAGE[del]}"
    }
    if $force; then
      log::warn "removing '$passname'"
      rm -r -- "$passname"
      log::info "directory removed"
      exit 0
    else
      log::warn "removing '$passname' and its contents"
      if general::ask_confirm "are you sure you wish to continue?"; then
        rm -r -- "$passname"
        log::info "directory removed"
        exit 0
      else
        error::die "aborting"
      fi
    fi
  elif [[ -f $passname.gpg ]]; then
    if $force; then
      log::warn "removing '${passname}.gpg'"
      rm -- "${passname}.gpg"
      log::info "file removed"
      exit 0
    else
      log::warn "removing '${passname}.gpg'"
      if general::ask_confirm "are you sure you wish to continue?"; then
        rm -- "${passname}.gpg"
        log::info "file removed"
        exit 0
      else
        error::die "aborting"
      fi
    fi
  else
    error::die "no matching keychain/passfile was found"
  fi
}

# --- FUNCTION: pm_cmd_edit [args:array] --- #
pm_cmd_edit() {
  # shift option index
  OPTIND=1; shift
  # define vars
  local passfile tempfile
  # only need a single positional argument
  [[ $# -eq 1 && -n $1 ]] || {
    log::error "missing required argument <password-name>"
    error::die "${PM_CMD_USAGE[edit]}"
  }
  # parse keychain/passname
  passfile=$(pm_parse_keychain_passname "$1") || error::die "unable to parse keychain/passname"
  # validate
  pm_validate_keychain "$passfile"
  # get gpg recipients
  pm_get_gpg_recipients "${passfile%/*}"
  # secure tempfile for editing
  pm_make_tempdir
  tempfile="$(mktemp -u "${PM_VAR_TEMP_DIR}/XXXXXXXXXX")-${1//\//-}.txt"
  # decrypt $passfile into $tempfile and open in $PM_VAR_EDITOR
  gpg -d -o "$tempfile" "$passfile" > /dev/null 2>&1 || error::die "failed to decrypt"
  "$PM_VAR_EDITOR" "$tempfile"
  [[ -f $tempfile ]] || error::die "file was not saved"
  # compare $passfile with $tempfile to see if changes were made using diff
  gpg -d -o - "$passfile" 2> /dev/null | diff -q - "$tempfile" > /dev/null && {
    log::info "no changes made"
    exit 0
  }
  # we have changes, save and encrypt to $passfile
  gpg -e "${PM_GPG_RECIPIENTS[@]}" -o "$passfile" "$tempfile" || error::die "failed to encrypt"
  log::info "changes have been saved to '$passfile'" "encryption complete"
}

# --- FUNCTION: pm_cmd_gen [args:array] --- #
pm_cmd_gen() {
  # shift option index
  OPTIND=1; shift
  # initiate vars
  local len noformat nosymbols opts out
  # set initial values
  noformat=false
  nosymbols=false
  len=${PM_CONF[default_len]}
  # normalise given options and evaluate
  opts=$(getopt --options l:np --long length:,no-symbols,plain --name "$PM_VAR_SCRIPT_NAME" -- "$@")
  eval set -- "$opts" ## not a huge fan of this but imo it beats manually parsing everything..
  # loop through given options
  while true; do
    case "$1" in
      -l | --length) len="${2:-null}"; shift 2 ;;
      -n | --no-symbols) nosymbols=true; shift ;;
      -p | --plain) noformat=true; shift ;;
      --) shift; break ;;
    esac
  done
  # length validation
  [[ $len == "null" ]] && {
    log::error "length option was used but no value was given"
    error::die "${PM_CMD_USAGE[gen]}"
  }
  [[ $len =~ ^[0-9]+$ ]] || error::die "length must be a whole number"
  [[ $len -lt ${PM_CONF[min_len]} || $len -gt ${PM_CONF[max_len]} ]] && {
    log::error "length must be between ${PM_CONF[min_len]} and ${PM_CONF[max_len]}"
    error::die "${PM_CMD_USAGE[gen]}"
  }
  # generate output either std base64 or url-safe base64
  if $nosymbols; then
    out=$(base64 --wrap=0 /dev/urandom | tr -d '=+/' | head -c "$len")
  else
    out=$(base64 --wrap=0 /dev/urandom | head -c "$len")
  fi
  # send to terminal
  if $noformat; then
    printf '%s\n' "$out"
  else
    log::info "$out"
  fi
}

# --- FUNCTION: pm_cmd_init [args:array] --- #
pm_cmd_init() {
  # shift option index
  OPTIND=1; shift
  # initiate vars
  local gpgid keychain_dir opts subdir
  # set initial values
  subdir=""
  keychain_dir=${PM_VAR_KEYCHAIN_ROOT_DIR}
  # normalise given options and evaluate
  opts=$(getopt --options p: --long path: --name "$PM_VAR_SCRIPT_NAME" -- "$@")
  eval set -- "$opts"
  # loop through given options
  while true; do
    case "$1" in
      -p | --path) subdir="${2:-null}"; shift 2 ;;
      --) shift; break
    esac
  done
  # validate path and ensure we have a gpgid
  [[ $# -eq 1 && -n $1 ]] || {
    log::error "missing required argument <gpg-id>"
    error::die "${PM_CMD_USAGE[init]}"
  }
  [[ $subdir == "null" ]] && {
    log::error "path option was used but no value was given"
    error::die "${PM_CMD_USAGE[init]}"
  }
  # set gpgid
  gpgid=$1
  # amend keychain_dir if needed and validate
  [[ -z $subdir ]] && subdir=${PM_VAR_KEYCHAIN_DEFAULT_SUBDIR}
  keychain_dir=$(printf '%s' "${keychain_dir}/${subdir}" | sed 's|//*|/|g')
  [[ -d $keychain_dir ]] && error::die "keychain sub-directory already exists, will not re-initialise"
  # create new keychain directory and gpg_id file
  mkdir -p "$keychain_dir" > /dev/null 2>&1 || error::die "failed to create '$keychain_dir'"
  printf '%s\n' "$gpgid" > "${keychain_dir}/.init" ## not using this for signing/validation (yet)
  # info
  log::info "keychain directory created '$keychain_dir'"
  log::info "keychain (${keychain_dir##*/}) has been initialised using GPG ID '${gpgid}'"
}

# --- FUNCTION: pm_cmd_list [args:array] --- #
pm_cmd_list() {
  # shift option index
  OPTIND=1; shift
  # define vars
  local keychain output
  # build keychain directory path
  keychain=${PM_VAR_KEYCHAIN_ROOT_DIR}
  # have we been given a keychain option?
  [[ $# -eq 1 && -n $1 ]] && {
    [[ ${1,,} =~ ^[a-z0-9\-]+$ ]] || error::die "invalid keychain name format"
    keychain=${PM_VAR_KEYCHAIN_ROOT_DIR}/${1}
  }
  # validate
  [[ -d $keychain ]] || error::die "'$keychain' does not exist"
  # list passfiles
  output=$(pm_build_file_tree "$keychain")
  [[ -z $output ]] && {
    log::info "nothing to list"
    exit 0
  }
  log::info "listing passfiles recursively from '$keychain'"
  printf '\n%s\n\n' "$output"
}

# --- FUNCTION: pm_cmd_show [args:array] --- #
pm_cmd_show() {
  # shift option index
  OPTIND=1; shift
  # define vars
  local noformat opts pass passname
  # set initial values
  noformat=false
  # get options and evaluate
  opts=$(getopt --options p --long plain --name "$PM_VAR_SCRIPT_NAME" -- "$@")
  eval set -- "$opts"
  # loop options
  while true; do
    case "$1" in
      -p | --plain) noformat=true; shift ;;
      --) shift; break ;;
    esac
  done
  # do we have <passname>
  [[ $# -eq 1 && -n $1 ]] || {
    log::error "missing required argument <password-name>"
    error::die "${PM_CMD_USAGE[show]}"
  }
  # parse keychain/passname
  passfile=$(pm_parse_keychain_passname "$1") || error::die "unable to parse keychain/passname"
  # validate
  pm_validate_keychain "$passfile"
  # decrypt and show
  pass=$(gpg -d "$passfile" 2> /dev/null) || error::die "failed to decrypt"
  if $noformat; then
    printf '%s\n' "$pass"
  else
    printf '%s\n' "------------------------------"
    printf '%s\n' "$pass"
    printf '%s\n' "------------------------------"
  fi
  # clear terminal after delay
  (sleep "${PM_CONF[clear_delay]}"; clear) &
  disown
}

#### DISPATCHER ###########################################

main() {
  # initial checks, setup etc
  pm_check_dependencies
  pm_check_for_gnu_getopt
  pm_build_conf_array
  pm_build_colours_array
  pm_build_cmd_usage_array
  # ensure we have a command to process
  [[ $# -eq 0 ]] && {
    log::error "missing command"
    error::die "see '$PM_VAR_SCRIPT_NAME help' for available commands"
  }
  # decide what we are doing
  case "$1" in
    add)               pm_cmd_add "$@" ;;
    del)               pm_cmd_del "$@" ;;
    edit)              pm_cmd_edit "$@" ;;
    gen)               pm_cmd_gen "$@" ;;
    init)              pm_cmd_init "$@" ;;
    list)              pm_cmd_list "$@" ;;
    show)              pm_cmd_show "$@" ;;
    help|--help)       pm_usage ;;
    version|--version) pm_version_info ;;
    *)                 log::error "command not found '$1'"; pm_usage ;;
  esac
}

#### RUN ##################################################

main "$@" || {
  error::die "$PM_VAR_SCRIPT_NAME main() failed"
}
