#!/usr/bin/env python3
# patch-template.py < template.jinja > patched.jinja
# Makes Qwen's chat template accept the tool_reference messages that Claude Code sends
import re, sys

BRANCH = """{0}{{%- elif item.get('type') == 'tool_reference' -%}}
{0}    {{{{- 'Tool loaded: ' ~ (item.get('tool_name') or item.get('name') or '') -}}}}
"""
ERROR = r"^( *)\{%- else -%\}\s*\{\{- raise_exception\('Unexpected content part type"

text = sys.stdin.read()
if "'tool_reference'" in text:
    sys.exit("The template already accepts tool_reference")
text, count = re.subn(ERROR, lambda m: BRANCH.format(m[1]) + m[0], text, flags=re.M)
if count != 1:
    sys.exit("The template has changed, so add the branch by hand")
sys.stdout.write(text)
