# Shell scripting language

Differences from bash:
- you can redirect to/from variables.
- commands can span multiple lines without `\`, but semicolons are required.
- any command that returns a non-zero exit code crashes the process, no matter if in a pipe, function, or anywhere. It's treated more like an exception analagous to how they work in other languages. They can be caught with `@catch`.
- builtins are referenced with '@'.
- you can define inline scripts which have their own scopes, `$argv`, and status return codes.
- variable substitution and command substitution are folded into the same concept using `()`. `()` can contain a command or a variable name and will substitute the variable value or the stdout of the command accordingly.
- if statements use the stdout from any command, rather than using the `test` command and using exitCode.
- you don't need quotes everytime you reference a variable. Bash parses command arguments _after_ expanding variables, which means if a variable contains a space, it turns into 2 separate command arguments. that's almost never the desired behavior - instead, this language parses arguments before expanding out variables (similar to fish), which means spaces are included in the arguments as-is. this is what you reasonably expect as a user and doesn't have any hidden surprises.

Reserved variables:
- $% (stdout pipe)
- $argv

# TODO
- [ ] basic system commands
- [ ] substitutions - commands only, no inline scripts or variables
- [ ] variables - `@var`/`@const` and variable substitution
- [ ] redirects
- [ ] `$%` - pipe variable
- [ ] inline scripts
- [ ] `@if`
- [ ] lists (`$argv[n]`) and `@each`
- [ ] `@catch`
- [ ] `@return`/`@exit`
- [ ] functions - `@fn` and function calls
- [ ] raw string ''
- [ ] multiline string \\
- [ ] unrwap statuscode from a command with `@status`
- [ ] `@switch`
- [ ] some kind of concurrency, like `&`, but rethinking it a bit
- [ ] `@argparse`

# Open Questions

For the `$%` variable to work, it means stdout would have to be copied... what to do in this case?
- have `%` be a special pipe operator that doesn't actually set the stdin of the next command - instead, it sets `$%`. makes it so you have to choose one or the other.

Currently all modes of non-zero exit code handling involve discarding stdout. Should there be something that still allows stdout regardless of exit code? Maybe a `@nothrow some-command` or something?

# Spec

This basically follows the Postgres docs and how they define a command's "grammar" ([Example](https://www.postgresql.org/docs/19/sql-insert.html)). There are some differences here though:

1. `NOT a b c` means match everything except those characters.
2. `"a"` means use the literal character, useful for `|`, `{`, and `}`.
3. `*` means match any character.

## Special Characters

These characters cannot be used without wrapping in a `''` or `\\` string:

```
{ } ( ) > < | ;
```

# script

Scripts are multiple blocks separated by `;`.

```c
[ **block** ... ]
```

# block

 A "block of code". More specifically, everything between the start of a line and a semicolon.

 ```c
[ **command** | **inline_script** ] ;
```

# command

Basic command syntax. Commands can have optional redirects, including builtins. Commands can also be piped similar to bash. If you use a stdout redirect and pipe the output of the command, nothing will be piped

```c
{ **system_command** | **builtin_command** | **function_call** } [ **redirect** [ ... ] ] [ "|" ... ]
```

# redirect

`>` and `<` work like bash. `e>` is stderr. You can only have one of each.

```c
{ > | < | e> } { **variable_name** | **string** }
```

# string

A series of characters that can contain a **substitution** anywhere in it. Whitespace is not allowed.

```c
{ [ NOT " " "\n" "\t" ] * | **substitution** }[ ... ]
```

# system_command

One or more **string**s separated by whitepsace. The first **string** cannot start with "@". 

```c
{ NOT @ }**string** [ **string** ] [ ... ]
```

# variable_name

A series of characters which starts with a `$`.

```c
${ * }[ ... ]
```

# inline_script

A whole **script** contained within curly braces. Gets its own variable scope, `$argv`, and returns it's own status code. If the status code is non-zero, it will bubble up until something handles it, or the process will crash. An **inline_script** can be provided on it's own in place of a command to run a series of commands in their own scope. **inline_script**s can only be passed as arguments to **builtin_command**s. You can provide an **inline_script** to a **substitution** though, which will capture all the stdout of the script and substitute it. 

```c
"{" **script** "}"
```

# substitution

Runs the **command** or **inline_script** passed to it, captures it's stdout, and substitutes it in place. Multiple **command**s can be piped. For **inline_script**s, the entire stdout from the script is captured. For **variable_name**s, the value of the variable is substituted.

```c
( **command** | **inline_script** | **variable_name** )
```

# builtin_command

Builtin commands all start with `@`. They appear as normal commands, but are allowed to do special things.

```c
{
  **variable_initializer** | 
  **function_definition** |
  **if_statement** |
  **each_statement** |
  **catch_statement** |
  **status_statement** |
  **exit_return_statement**
}
```

# variable_initializer

Variables can be mutable or constant. A **variable_name** on the left hand side is shorthand for substituting that value. For example, `@var $thing = $thing2` is shorthand for `@var $thing = ($thing2)`.

```c
{ @var | @const } **variable_name** = { **variable_name** | **string** }
```

# function_declaration

Function declarations are the keyword `@fn`, then the name of the function, followed by an optional space-separated list of parameters, followed by an **inline_script**. Function names always start with `!`. Any parameters provided are created as variables in the **inline_scripts**'s scope. They are also set in the **inline_script**'s `$argv`.

```c
@fn !{ * } [ **variable_name** ... ] **inline_script**
```

# funtion_call

Basically like a command, but it starts with a `!`. It can be followed by one or more **string**s as parameters. Parameters are positional. If more parameters are given than what's in the declaration, they are still appended to the function's `$argv`.

```c
!{ * } [ **string** ... ]
```

# if_statement

If statements take the substituted value and decide if it's truthy or not. The rules for truthiness are as follows:
- If the value can be converted to a number, then 0 is true and false is non-zero.
- If the value is either of the strings `true` or `false`, then it's treated accordingly.
- Otherwise, it defaults to false.

To use the og `test`/`[` command, you can call those and unwrap the statusCode using `@status`: `@status [ ($var) -eq true ]`

```c
@if **substitution** { **inline_script** | **command** }
[ @elif **substitution** { **inline_script** | **command** } ... ]
[ @else { **inline_script** | **command** } ]
```

# each_statement

Loops over a list. First variable is the list. The `()` after that is an optional list delimiter (defaults to '\n'). 2nd variable is the capture variable. 3rd is the index capture.

```c
@each **variable_name** [ ( * ) ] as **variable_name** [ **variable_name** ] 
{ **inline_script** | **command** }
```

# catch_statement

Runs an **inline_script** or **command**, and catches if any command returns a non-zero status code. The second **inline_script** or **command** then runs with the provided variable in its scope. The variable is set to the value of the failing status code, and the stdout from the failing **inline_script** or piped **command** chain is discarded. This prevents the non-zero status code from crashing the process, so it can be handled safely. This also handles if a **function_call** uses `@return` with a non-zero status code.

```c
{ **inline_script** | **command** } @catch [ **variable_name** ] { **inline_script** | **command** }
```

# status_statement

Runs an **inline_script** or **command**, captures it's stdout, and replaces it with the returned status code. The status code becomes the stdout of the `@status` command, and the stdout of the **inline_script** or **command** is discarded. If a non-zero status code is thrown at some point during an **inline_script** or piped **command** chain, it is aborted, and the failing command's status code is used as the stdout. This prevents the non-zero status code from crashing the process. `@status` itself will never throw a non-zero exit code.

```c
@status { **inline_script** | **command** }
```

# exit_return_statement

`@exit` quits the entire process with the given exit code. `@return` exits an **inline_script** block and sets it's exit code to **number**. `@exit` can be used inside of **inline_script**s and will quit the entire process as expected. `@return` could technically be used at the top level of a script file to do the same as `@exit`, but it's preferred to use `@exit` instead for clarity, since the process _will_ exit regardless. The exit code defaults to `0`.

```c
{ @exit | @return } [ **number** ]
```

where **number** is any integer.
