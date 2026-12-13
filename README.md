# a-TOML-syntax-flavour

A parser and manipulation library, written in **Java** with **JFlex** and **CUP**, for a small TOML-style configuration language that adds **sections that inherit from other sections**, **references between variables** and **file imports**.

Given a configuration file, the program builds an in-memory data structure holding the values of every variable of every section, validates it, and can serialize it back to valid source (preserving comments).

## Table of contents

- [a-TOML-syntax-flavour](#a-toml-syntax-flavour)
  - [Table of contents](#table-of-contents)
  - [Features](#features)
  - [Requirements](#requirements)
  - [Building and running](#building-and-running)
    - [How the build works](#how-the-build-works)
  - [The configuration language](#the-configuration-language)
    - [Example](#example)
    - [Syntax reference](#syntax-reference)
    - [Grammar](#grammar)
  - [Semantics](#semantics)
    - [Inheritance](#inheritance)
    - [References](#references)
    - [Imports](#imports)
    - [Comments](#comments)
  - [API](#api)
  - [Architecture](#architecture)
  - [Diagnostics](#diagnostics)
  - [Repository structure](#repository-structure)
  - [Demo files](#demo-files)

## Features

* **Lexer and parser** for the configuration language (sections, assignments, `inherit`, references, `import`, comments).
* **Validation** of the parsed configuration: undefined `inherit` targets, cyclic `inherit` chains (`dfsHasCycle`), unresolvable or cyclic references (`resolveReference`).
* **Value lookup**: given a section and a variable name, return its value by following the chain of references and `inherit` directives.
* **Safe removal** of a whole section or of a single binding, iteratively pruning any references that become unresolvable.
* **Import** of other configuration files, with protection against importing the same file twice.
* **Pretty-printer** that serializes the data structure back into syntax accepted by the parser, keeping the original comments next to the elements they belong to.

## Requirements

| Tool  | Version      |
| ----- | ------------ |
| JFlex | 1.9.1        |
| CUP   | 11b-20160615 |
| Java  | 8 or newer   |

JFlex and CUP are bundled in `libs/`, so only a JDK (`javac` + `java`) is needed. The project targets Java 8; the build and the demos were verified with a JDK 21 compiler.

## Building and running

```bash
make          # generate lexer and parser, compile everything into build/
make demo     # run the parser on the demo files in tests/
make clean    # remove build/
```

To parse your own files, run the compiled `Main` class with one or more paths:

```bash
java -cp libs/java-cup-11b-runtime.jar:libs/jflex-full-1.9.1.jar:build Main path/to/file.cnf [other files...]
```

For each file the program prints the file name, any diagnostics, and — if the file is valid — the pretty-printed configuration.

> **Note:** JFlex's runtime classes (`jflex.base.Pair`) are used by the generated code, so `jflex-full-1.9.1.jar` must be on the classpath at run time, as in the command above.

### How the build works

1. **JFlex** generates `Lexer.java` from `templates/lexer.jflex`, using the custom skeleton `src/skeleton.nested`, which adds support for **nested input streams** (`yypushStream` / `yypopStream`). This is what makes `import` possible.
2. **CUP** generates `Parser.java` and `ParserSym.java` from `templates/parser.cup`.
3. `javac` compiles the generated sources together with the hand-written ones in `src/`.

## The configuration language

A valid file contains **zero or more `import` directives** and **at least one section**. Each section contains **zero or more `inherit` directives** and **at least one assignment**.

### Example

```
import <../glob/file1.cnf>

[nomesez1]
# this is a comment
var1 = 3
var2 = "don't say cat"

[nomesez2]
miao = true
var1 = $nomesez1.var2

[nomesez3]
inherit nomesez1
inherit nomesez2
miao = false
```

### Syntax reference

| Element        | Syntax                     | Notes                                                                          |
| -------------- | -------------------------- | ------------------------------------------------------------------------------ |
| Section header | `[name]`                   | `name` must start with a letter, followed by letters, digits or `_`; no spaces |
| Assignment     | `name = value`             | a section must contain at least one assignment                                 |
| Integer        | `42`                       | non-negative decimal integers only                                             |
| String         | `"text"`                   | delimited by double quotes; no escape sequences                                |
| Boolean        | `true` / `false`           | lowercase only                                                                 |
| Reference      | `$name` or `$section.name` | refers to another variable (see [Semantics](#semantics))                       |
| Inheritance    | `inherit section`          | placed right after the section header, before the assignments                  |
| Import         | `import <path>`            | resolved relative to the directory of the file being parsed                    |
| Comment        | `# ...`                    | runs to the end of the line                                                    |

`inherit` and `true`/`false` are reserved words, so they cannot be used as variable names.

### Grammar

Simplified from `templates/parser.cup`:

```
file          ::= sections
sections      ::= sections section | section
section       ::= SECTION inherit_list assignments
                | SECTION assignments
inherit_list  ::= inherit_list inherit | inherit
inherit       ::= "inherit" IDENTIFIER
assignments   ::= assignments assignment | assignment
assignment    ::= IDENTIFIER "=" ( NUMBER | STRING | BOOL | REFERENCE )
```

`import` directives and comments are handled entirely by the lexer, so they do not appear in the grammar.

## Semantics

### Inheritance

`inherit B` makes section `B`'s variables visible from the current section. `inherit` directives have **global scope**, meaning a section can be inherited before it is defined in the file.

When a section inherits several sections, the **last** `inherit` takes precedence; lookups proceed depth-first through the inheritance chain. A repeated `inherit` in the same section produces a warning.

```
[a]
x = 1
[b]
x = 2
[c]
inherit a
inherit b
y = $x          # resolves to 2 (b wins over a)
```

### References

* `$name` is **unqualified**: it is looked up first among the current section's own assignments, then through its inherited sections.
* `$section.name` is **qualified**: lookup starts in `section` (including whatever that section inherits).
* If the referenced variable is itself a reference, the chain is followed until a concrete literal value (integer, boolean, or string) is reached. Each step is resolved in the context of the section where the variable was found.
* Chains of references that loop back on themselves are detected and reported as `CYCLE`.

### Imports

`import <file>` is expanded by the lexer: the imported file is read as if its text appeared at that point, so its sections become part of the same configuration (in the demos, `demo4.txt` imports `demo5.txt` and then inherits its `demo5sez1` section).

* Paths are resolved relative to the directory of the **file passed on the command line** (the initial input file), also for imports nested inside other imports.
* A file already imported in the same run is skipped with a warning (`File "..." was already imported`), which prevents import loops.
* A missing or unreadable file aborts parsing with a runtime error.

### Comments

Comments are not part of the semantic data structure, but they are recorded in `lexer.annotatedComments` (`AnnotatedComments`) and re-emitted by the pretty-printer:

* comments before the first section are printed at the top of the output;
* comments immediately before an assignment stay attached to that assignment;
* comments at the end of a section stay at the end of that section.

## API

The core class is `Configuration`, a `LinkedHashMap<String, Section>` (section name → section, in definition order).

| Method                                                       | Description                                                                                                                                                                                        |
| ------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `boolean validate()`                                         | checks inherit targets, inherit cycles (`dfsHasCycle`), and that every reference resolves to `resolveResult.OK` (`resolveReference`); prints the reason to `stderr` and returns `false` on failure |
| `Optional<?> getRValueFromName(String section, String name)` | value of a variable after following references and `inherit` chains; `Optional.empty()` if it cannot be resolved                                                                                   |
| `void removeSection(String section)`                         | removes a section, drops it from every `inherit` list, iteratively prunes bindings that become unresolvable via `prune()`, and removes sections left with no bindings                              |
| `void removeBinding(String section, String name)`            | removes the specified binding and iteratively prunes any dependent bindings that become unresolvable via `prune()`                                                                                 |
| `void prettyPrint(AnnotatedComments comments)`               | writes the configuration to standard output in valid syntax, with comments                                                                                                                         |

Supporting types:

| Class               | Role                                                                                                          |
| ------------------- | ------------------------------------------------------------------------------------------------------------- |
| `Section`           | a section: `name`, list of `inherits`, ordered map of `assignments`                                           |
| `Assignment<T>`     | a binding: `lValue` plus an `Either` — a literal (`Integer`, `String`, `Boolean`) or a reference              |
| `Either<L, R>`      | minimal sum type for "literal or reference"                                                                   |
| `Triple<T, U, V>`   | result of reference resolution: `resolveResult` (`OK`, `CYCLE`, `INVALID`), section where it was found, value |
| `Preprocessor`      | opens imported files and remembers which were already imported                                                |
| `AnnotatedComments` | associates comments with the section or assignment that follows/ends them                                     |

`Main` is a command-line driver: it parses and validates each file given as argument and pretty-prints it. The removal methods are part of the library but are **not** exposed through the command line.

## Architecture

```text
file ──► Lexer (JFlex) ──► Parser (CUP) ──► Configuration ──► validate() ──► prettyPrint()
           │    ▲                              │                 │                 ▲
           │    └── Preprocessor (imports)     │                 └── dfsHasCycle   │
           │                                   │                     resolveRef.   │
           │                                   └── API: getRValueFromName,         │
           │                                            removeSection, removeBinding
           └── AnnotatedComments ──────────────────────────────────────────────────┘
```

* **Lexer** (`templates/lexer.jflex`): recognises keywords, section headers, identifiers, `$references`, strings, numbers and comments. Because `import` directives are handled directly here, the Parser grammar does not include import lists. On `import <path>` it asks the `Preprocessor` for the file and pushes it onto the stream stack; at end of an imported file it pops back to the importing one.
* **Parser** (`templates/parser.cup`): builds `Section` and `Configuration` objects directly from the grammar actions (implementing the second data-structure option specified by the project assignment). It reports duplicate section names as a fatal error, and duplicate inherits or duplicate variable assignments as warnings (redefined variables are overwritten with the last value).
* **Configuration** (`src/Configuration.java`): owns validation, removal with iterative pruning (`prune()`), and pretty-printing:
  * **Inherit cycle detection (`dfsHasCycle`)**: sections form a directed graph whose edges are defined by `inherit` directives; cycles are detected via a **Depth-First Search (DFS)**.
  * **Reference resolution (`resolveReference`)**: a **DFS-based** procedure traversing both local/non-local variable references and `inherit` directives to resolve every variable to a concrete value (`resolveResult.OK`) or report `CYCLE` / `INVALID`.

## Diagnostics

| Message                                        | Kind    | Cause                                                    |
| ---------------------------------------------- | ------- | -------------------------------------------------------- |
| `Lexing failed: ...`                           | error   | unrecognised input                                       |
| `Parsing failed: ...`                          | error   | syntax error                                             |
| `Section X has already been defined`           | error   | the same section name appears twice (parsing is aborted) |
| `Variable X has already been assigned`         | warning | duplicate variable in a section; the **last** value wins |
| `Duplicated inherit of X`                      | warning | the same `inherit` appears twice in a section            |
| `Invalid inherit to X`                         | error   | `inherit` of a non-existent section                      |
| `Cyclic inherit`                               | error   | sections inherit from each other in a loop               |
| `section.var resolve failed with INVALID`      | error   | reference to a non-existent section or variable          |
| `section.var resolve failed with CYCLE`        | error   | references form a loop                                   |
| `File "..." was already imported`              | warning | repeated import; the second one is ignored               |
| `Missing file argument` / `File ... not found` | error   | bad command-line usage                                   |

## Repository structure

```text
.
├── Makefile
├── README.md
├── libs/
│   ├── jflex-full-1.9.1.jar         # JFlex (generator + runtime)
│   ├── java-cup-11b.jar             # CUP (generator)
│   └── java-cup-11b-runtime.jar     # CUP runtime
├── templates/
│   ├── lexer.jflex                  # lexer specification
│   └── parser.cup                   # grammar and semantic actions
├── src/
│   ├── Main.java                    # command-line driver
│   ├── Configuration.java           # data structure, validation, lookup, removal, pretty-printer
│   ├── Section.java                 # section
│   ├── Assignment.java              # variable binding
│   ├── Either.java                  # literal-or-reference sum type
│   ├── Triple.java                  # resolution result
│   ├── Preprocessor.java            # import handling
│   ├── AnnotatedComments.java       # comment tracking
│   └── skeleton.nested              # custom JFlex skeleton with nested-stream support
└── tests/
    └── demo1.txt … demo5.txt        # demo inputs
```

Generated files (`build/`) should not be committed; adding `build/` to `.gitignore` is recommended.

## Demo files

`make demo` runs `Main` on `demo1.txt`–`demo4.txt` (`demo5.txt` is only imported by `demo4.txt`).

| File        | What it shows                                                          | Observed output                                                                                                                                  |
| ----------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `demo1.txt` | circular references `sez1 → sez2 → sez3 → sez1`                        | `sez1.var1 resolve failed with CYCLE`                                                                                                            |
| `demo2.txt` | variable `var1` assigned twice in `sez2`                               | warning `Variable var1 has already been assigned`; the file is printed with `var1 = "s"`                                                         |
| `demo3.txt` | section `sez1` defined twice                                           | `Section sez1 has already been defined` and `Parsing failed`                                                                                     |
| `demo4.txt` | `import`, `inherit` across files, qualified and unqualified references | `var5a` in `sez5` is `"a"` (inherited through `sez2` from the imported `demo5sez1`), `var5b` is `"ciao"`; then the full configuration is printed |

> The two lookups printed for `demo4.txt` (`var5a`, `var5b`) are hard-coded in `Main.java` for that specific file name.