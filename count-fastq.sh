#! /usr/bin/env bash

# count-fastq.sh Takes a FASTQ file (compressed or decompressed) and counts how many reads are stored, then outputs the number of reads and file name. 

set -euo pipefail

name="${1:+${1##*/}}"   # If argument given, variable name becomes file name with file path stripped.
name="${name:-stdin}"   # If file was piped, name becomes stdin.

# Preprocesing checks: checks if argument or piped input provided, file is empty and nothing is piped in, and file exists in directory. 
# Prints error message if conditions are not met.
if [[ -n "${1:-}" && ! -r "${1:-}" ]]; then	#If input file not empty (-n) AND file is not readable (-r) then trigger error.
    	printf "\nError: Missing target file path or file cannot be read.\n" >&2
	printf "Usage: count-fastq.sh <path_to_fastq_file> (or pipe input).\n\n" >&2
	exit 1
elif [[ -z "${1:-}" && -t 0 ]]; then	#If input file is empty (-z) AND no input was piped (it) then trigger error.
	printf "\nError: Missing arugument or piped input.\n" >&2
        printf "Usage: count-fastq.sh <path_to_fastq_file> (or pipe input).\n\n" >&2
	exit 1
elif [[ -n "${1:-}" && ! -f "${1:-}" ]]; then		#If input file is not a regular file (e.g., directory) (-f) then trigger error.
    	printf "Error: '%s' is not a regular file.\n" "${1:-}" >&2
    	exit 1
fi

if [[ -n "${1:-}" ]]; then
	path="${1:-}"
else 
	tmp=$(mktemp) || exit 1
	trap 'rm -f "$tmp"' EXIT
	cat > "$tmp"
	path="$tmp"
fi

type=$(file --brief --mime-type "$path")
case "$type" in
	application/gzip|application/x-gzip) reader=(gzip -dc) ;;
	application/x-bzip2) reader=(bzip2 -dc);;
	application/x-xz) reader=(xz -dc) ;;
	text/plain|application/x-empty) reader=(cat) ;;
	*)
		printf "Error: %s has unsupported type (%s)\n" "$name" "$type" >&2
		exit 1
	;;
esac

# programme for running awk command, non-exhaustive checks to validate it is a valid FASTQ file. 
prog='
        NR % 4 == 3 && substr($0,1,1) != "+" {		# Checks every 3rd line out of 4 lines starts with a +, if not prints error.
           printf "Error: %s at line %d must start with +\n\n", fname, NR > "/dev/stderr"
           failed = 1
           exit 1 }
        NR % 4 == 1 && substr($0,1,1) != "@" {		# Checks if all ID line begins with @, otherwise prints error.
           printf "Error: %s at line %d must start with @\n\n", fname, NR > "/dev/stderr"
           failed = 1
           exit 1 }
        NR % 4 == 2 { len1 = length($0) }		# Checks if the sequence length and quality score length matches for each read, otherwise prints error.
           NR % 4 == 0 && length ($0) != len1 {
                printf "Error: %s at line %d - length (%d) does not match line %d (%d)\n\n", fname, NR, length($0), NR-2, len1 > "/dev/stderr"
                failed = 1
                exit 1 }
        END {
                if (failed) exit 1		# If any of the above fails then exits awk.
                if (NR == 0) {			# If file is empty then prints error.
                        printf "Error: %s is an empty file.\n", fname > "/dev/stderr"
                        exit 1
                } else if (NR % 4 != 0) {	# If total line length is not divisible by 4, then prints error.
                        printf "\nError: %s may not be a FASTQ file or may be corrupted.\n", fname > "/dev/stderr"
                        exit 1
                } else { print NR/4 }}		# Outputs number of reads (i.e., total lines divided by 4).
'
if ! num_of_reads=$("${reader[@]}" "$path" | awk -v fname="$name" "$prog"); then	# Goes through each line in the file and checks above 'prog' conditions are met.
        printf "Validation failed for %s.\n" "$name" >&2
        exit 1
fi

# Output number of reads and filename.
printf "%s %s\n" "$num_of_reads" "${name}"
