# Variables
@var $desktop = $XDG_CURRENT_DESKTOP;
@var $file = ($HOME)/.config/niri/screenshare-mode.kdl;
@const $state_file = /tmp/screenshare-mode-on;
# TODO: should empty/uninitialized declarations be allowed?

# the next 2 lines are equivalent
cat myfile.txt > $my_new_variable; # If this variable doesn't exist, it will be created. If it does exist, it will be overwritten.
@var $my_new_variable = (cat myfile.txt);
# TODO: appending with '>>' - should that be a thing?

# cmd is an imaginary command used for demonstrating how input and output works in various ways.
# It reads stdin and then prints some result to stdout. It may print to stderr as well.
# It can also take input and output files as argument flags.
# Pretend that $input and $output have been initialized before this.
cmd < $input > $output;
cmd < $input > $output e> /dev/null; # redirect stderr
echo ($input) | cmd > $output;
echo ($input) | cmd --output=($output); # No "" needed around the variable substitution like bash.
cmd --input=($input) > $output;
cmd --input=($input) --output($output);

# If statements are a special keyword command.
# The first argument is a value that will be interpreted as true or false.
# The second argument is a script block.
#
@if (eq ($desktop) niri) {
  niri msg output DP-1 mode ...;
  niri msg output DP-2 on;
  rm ($file);
  rm ($state_file);
} @elif (eq ($desktop) gnome) {
  do-stuff;
} @else {
  kscreen-doctor ...;
  kscreen-doctor output.DP-2.enable;
};


# TODO: loops. which means we need to define lists.


# Multiline string instead of heredoc
echo
  \\input {
  \\  mouse {
  \\    accel-speed 0
  \\  }
  \\}
  > ($file); # Substitutes the value in $file, and since it's a redirection, it interprets it as a filepath.

touch ($state_file);


# status code handling
# Append @catch
failing-command --arg1 foobar @catch $e {
  echo 'we fucked up';
  @exit $e; # exit probably needs to be a keyword
};


# Inline scripts
# The same exact rules as the script at the file level, but encapsulated for just these lines that are within the {}.
# Script rules:
# - $argv is a list of parameters set before the script runs.
# - if any command returns a non-zero exit code, execution stops.
# - if no return code is set, it defaults to 0.
# @return sets the script's status code. @exit quits the entire shell process.
# @return or @exit could be used at the root level script to achieve the same thing, but we should enforce using @exit at the top level for clarity, because the shell is always guaranteed to quit after a top level @return/@exit.
{
  echo 'starting error-prone section';
  successful-command | failing-command --arg1 foobar;
  @return 0;
}


cat myinputfile.txt |
  failing-command @catch $e { # QUESTION: if the error is caught, does that ignore/delete failing-command's stdout?
    echo 'default value'
  } |
  echo # ($%) this var is commented out because it breaks syntax highlighting in Zed. Pretend it's there.
  # could echo 'default value', or something else if the command didn't fail.


# functions/reusable code
@fn !fif $param1 $param2 {
  @const $cmd = $param1; # $cmd no longer exists outside of this function.
  fzf | ($cmd) ($%);
};

!fif zeditor; # functions are called the same way as commands, they just start with a ! to let the shell know it's a function and not a command.


# simple primitives
# - scripts
#   - scripts can be created inline with {}. they get their own argv and variables.
#   - script's input is $argv or stdin. output is statusCode and stdout.
# - commands
#   - some commands are builtins that start with '@'. they are parsed like regular commands, but are run by the shell. this means they can also be used in command substitution.
# - $variables
# - piping |
# - (command/variable substitution)
# - 'raw strings' and \\multiline strings
# - someday:
#   - parallelism (some new way to think about shell background jobs.)
#
# rules
# - sane, modern syntax (no writing esac/fi)
# - nothing ambiguous (bash default variable values, variable interpolation rules in strings (single or double quote?))
# - control flow should be special syntax handled by the shell, rather than if/while/for/switch cosplaying as "commands"
#   - it should feel like Svelte or PHP - something that is layered on top of the existing base language.
#   - You "break out of the basic HTML and write PHP code" - here you break out of the basic shell commands and write control flow.
#   - it should still _look_ like it sticks to the basic primitives, though... even if it doesn't under the hood. This reduces mental overhead.
# - non-shitty error handling (do i do set -e or pipefail or whatever??? just do what a sane person would expect)
#   - for this i think it means any non-zero status code should crash the program, unless it's a caught error.
# - Simplicity is:
#   - low mental overhead
#   - feels instantly familar, things do what you expect
#   - has very few features/moving parts to remember (only a few primitives)
