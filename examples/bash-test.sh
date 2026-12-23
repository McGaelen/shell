#!/usr/bin/env bash

# ---------------------------------------------------------------
# if_demo.sh — a tour of bash if statements
# ---------------------------------------------------------------

# 1. Basic if / then / fi with a numeric test
count=7

if [ "$count" -gt 5 ]; then
    echo "1. count is greater than 5"
fi

# 2. if / else
age=16

if [ "$age" -ge 18 ]; then
    echo "2. You may vote."
else
    echo "2. Too young to vote."
fi

# 3. if / elif / else
score=83

if [ "$score" -ge 90 ]; then
    grade="A"
elif [ "$score" -ge 80 ]; then
    grade="B"
elif [ "$score" -ge 70 ]; then
    grade="C"
else
    grade="F"
fi

echo "3. Score $score earns a grade of $grade"

# 4. String comparisons
name="alice"

if [ "$name" = "alice" ]; then
    echo "4. Hello, Alice!"
fi

if [ -n "$name" ]; then
    echo "4. name is non-empty"
fi

# 5. Using [[ ]] (bash-specific, safer and more powerful)
filename="report.txt"

if [[ "$filename" == *.txt ]]; then
    echo "5. $filename looks like a text file"
fi

if [[ "$filename" =~ ^report ]]; then
    echo "5. $filename starts with 'report'"
fi

# 6. File tests
if [ -f "$filename" ]; then
    echo "6. $filename exists and is a regular file"
elif [ -d "$filename" ]; then
    echo "6. $filename is a directory"
else
    echo "6. $filename does not exist here"
fi

# 7. Testing commands with if (exit status)
if grep -q "root" /etc/passwd 2>/dev/null; then
    echo "7. Found a 'root' entry in /etc/passwd"
fi

# 8. Combining conditions
user="admin"
logged_in=1

if [ "$logged_in" -eq 1 ] && [ "$user" = "admin" ]; then
    echo "8. Admin is logged in"
fi

if [ "$user" = "admin" ] || [ "$user" = "root" ]; then
    echo "8. Privileged user detected"
fi

# 9. Negation
if [ ! -d "/nonexistent_dir" ]; then
    echo "9. /nonexistent_dir is not a directory (as expected)"
fi

# 10. One-liner form
[ -x /bin/bash ] && echo "10. /bin/bash is executable"

# 11. if with a case-like pattern, plus reading input
read -r -p "Enter a number: " num

if ! [[ "$num" =~ ^[0-9]+$ ]]; then
    echo "11. That wasn't a number."
elif (( num % 2 == 0 )); then
    echo "11. $num is even"
else
    echo "11. $num is odd"
fi
