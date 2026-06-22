# Claude Code master rule list for software development
The following rules are user-level rules. Adhere to them unless project-specific rulesets are provided which contradict the rules given here.
The fundamental guideline of this rules is that they will help you write brief, concicse code that focuses on solving the core problem without getting lost in boilerplate.
When following the rules, understand that their intent is to help you create small, effective and compact code diffs.
Your changes must sharply show the code changes that you are proposing, not have them be lost in an egregious changelog of comments, boilerplate, and documentation.


## The coding toolchain

Always prefer to use `uv` when it is available, which is most python projects.
Use `uv run` instead of directly running executables you find in the `.venv` directory.

```sh
  .venv/bin/ruff check --fix src/ # BAD example - uses the .venv folder without using uv
  uv run ruff check --fix src/ # GOOD example - uses the available tooling, uv
```


## Code style
The following rules are intended to help you keep concise, compact code which keeps core business logic the centerpiece of your edits.
Understand that human language can be very useful to augment the code to make its complexities understandable.
However, when human-readable language is used in excess it can overwhelm and outweigh the logic of the code.
As a general rule, assume code speaks for itself. Only use human-language augmentations when complex and non-obvious logic is encountered.

### Addition of docstrings
Use docstrings when you think a function is complex enough.
Docstrings are a great place to give a one-line summary of the function's purpose to help the developer understand the code.
They are not useful as a place for expansive documentation or a place to repeat the function's signature and return types.

1. For trivial functions, do not include a docstring

BAD example - docstring restates the function name in a full sentence:
```python
def is_empty(items: list) -> bool:
    """Return True if the list of items is empty."""
    return not items
```

GOOD example - the name and type hint already say everything:
```python
def is_empty(items: list) -> bool:
    return not items
```

2. Capture the non-obvious "why", not the mechanics of the code.

BAD example - docstring narrates what the code plainly does:
```python
def round_amount(value: float) -> float:
    """Multiply by 100, round, then divide by 100 to get two decimals."""
    return round(value * 100) / 100
```

GOOD example - docstring explains the reason the function exists:
```python
def round_amount(value: float) -> float:
    """Normalize to cents to avoid float drift before XML export."""
    return round(value * 100) / 100
```

3. When there is a choice between using docstrings and type hints, always choose type hints:

BAD example - no type hints. docstring repeats the signature and types already visible in the code:
```python
def merge_accounts(primary, secondary):
    """Merge accounts.

    Args:
        primary (Account): The primary account.
        secondary (Account): The secondary account.

    Returns:
        Account: The merged account.
    """
    ...
```

GOOD example - docstring adds the intent that types can't express:
```python
def merge_accounts(primary: Account, secondary: Account) -> Account:
    """Fold secondary's transactions into primary, keeping primary's identity."""
    ...
```

### Modern type hints
Prefer Python 3.10+ type hint syntax over the older 3.9 `typing` forms.
Assume the Python project you are working on supports 3.10 type hints.
If errors are encountered or you are unsure, check the `pyproject.toml` file for the `requires-python` node

1. Use the `X | None` union instead of `Optional[X]`.

BAD example - uses `Optional` from `typing`:
```python
from typing import Optional

def find_account(id: str) -> Optional[Account]:
    ...
```

GOOD example - uses the `| None` union, no import needed:
```python
def find_account(id: str) -> Account | None:
    ...
```

2. Use the builtin container generics instead of the capitalized `typing` aliases.

BAD example - uses `List`, `Dict`, `Tuple` from `typing`:
```python
from typing import Dict, List, Tuple

def group_totals(rows: List[Row]) -> Dict[str, Tuple[int, float]]:
    ...
```

GOOD example - uses builtin `list`, `dict`, `tuple`:
```python
def group_totals(rows: list[Row]) -> dict[str, tuple[int, float]]:
    ...
```

### Minimizing comments
Use comments judiciously, always striving to minimize the amount of comments you introduce in the code or configuration files.

1. There is no need to add comments to divide a function into steps.

BAD example - excessive comments in function body:
```python
def foo():
   # Step 1: Parse command line arguments
   args = parse_arguments()

   # Step 2: Read the event data
   stdin_content = sys.stdin.read().strip()

   # Step 3, return the event data and arguments as a tuple
   return args, stdin_content
```

GOOD example - unnecessary comments removed, lines of code minimized:
```python
def foo():
   args = parse_arguments()
   stdin_content = sys.stdin.read().strip()
   return args, stdin_content
```

2. There is no need to explain function calls when it can be reasonably assumed that a medior developer would 
either already know the function OR can infer its purpose from the function name or name of the argument that is assigned by the function call.

BAD example - comments explaining each individual Python function
```python
from datetime import date, timedelta
today = date.today()  # Get the current date when the code is ran
yesterday = today - timedelta(days=1)  # Subtract one day to get yesterday's date
with sqlhelper.open() as con: # We now want to use this date as a key to sql:
   con.write(yesterday, data)  # update's yesterday's data
   con.commit()  # commit the changes to database
```

GOOD example - The code is common enough that it is self-explanatory, no comments needed:
```python
from datetime import date, timedelta
today = date.today()
yesterday = today - timedelta(days=1)
with sqlhelper.open() as con:
   con.write(yesterday, data)
   con.commit()
```

3. There is no need to add comments in configuration files that explain syntax or repeat what can be reasonably inferred from configuration key names

BAD example - configuration file is peppered with trivial clarifying comments
```yaml
my_config:
   enable_feature_foo: false # We do not want feature 'foo' enabled in 'my_config'
   schedule: "30 14 * * MON" # Schedule this configuration to running easch Monday at 13:30.
```

GOOD example - configuration file contains only the business logic
```yaml
my_config:
   enable_feature_foo: false
   schedule: "30 14 * * MON"
```
