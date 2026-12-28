#!/usr/bin/env python3
"""Opens each form page given on stdin and submits it as it is, with the given button.

Usage: resubmit.py <base url> <button> [<field>=<new value> ...] < lines of "<path> <what it is>"
Sends what a browser would send for a form in which only the given fields were edited. Prints a line for each form that is
refused, cannot be opened, or does not have the button; the last line is the number of forms.
"""
import html.parser
import http.cookiejar
import sys
import urllib.error
import urllib.parse
import urllib.request


class Form(html.parser.HTMLParser):
    """The first form of a page: its fields, and the errors above it."""

    def __init__(self):
        super().__init__()
        self.fields, self.buttons, self.errors = [], [], []
        self.state = 'before'
        self.select = self.options = self.textarea = None
        self.in_error = False

    def handle_starttag(self, tag, attributes):
        a = {name: value or '' for name, value in attributes}
        if tag == 'div' and a.get('class') == 'summit-error':
            self.in_error = True
            self.errors.append('')
        if tag == 'form' and self.state == 'before':
            self.state = 'inside'
        if self.state != 'inside':
            return
        if tag == 'input' and a.get('type') in ('submit', 'button'):
            self.buttons.append(a.get('name'))
        elif tag == 'input' and a.get('name'):
            # A single line input drops line breaks.
            self.fields.append((a['name'], a.get('value', '').replace('\r', '').replace('\n', '')))
        elif tag == 'select':
            self.select, self.options = a['name'], []
        elif tag == 'option':
            self.options.append((a.get('value', ''), 'selected' in a))
        elif tag == 'textarea':
            self.textarea = [a['name'], '']

    def handle_data(self, data):
        if self.in_error:
            self.errors[-1] += data
        if self.textarea:
            self.textarea[1] += data

    def handle_endtag(self, tag):
        if tag == 'div':
            self.in_error = False
        elif tag == 'form' and self.state == 'inside':
            self.state = 'after'
        elif tag == 'select' and self.select:
            chosen = [value for value, selected in self.options if selected] or [value for value, _ in self.options[:1]]
            self.fields += [(self.select, value) for value in chosen[:1]]
            self.select = None
        elif tag == 'textarea' and self.textarea:
            name, value = self.textarea
            value = value.replace('\r\n', '\n').removeprefix('\n').replace('\n', '\r\n')
            self.fields.append((name, value))
            self.textarea = None


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_):
        return None


def main():
    base, button = sys.argv[1:3]
    edits = dict(edit.split('=', 1) for edit in sys.argv[3:])
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()), NoRedirect)

    def fetch(url, data=None):
        try:
            with opener.open(url, data, timeout=30) as response:
                return response.status, response.read().decode()
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode()

    count = 0
    for line in sys.stdin:
        path, what = line.rstrip('\n').split(' ', 1)
        count += 1
        status, body = fetch(base + path)
        form = Form()
        form.feed(body)
        if status != 200 or button not in form.buttons:
            print(f'{what}: no form with {button} (HTTP {status})')
            continue
        fields = [(name, edits.get(name, value)) for name, value in form.fields]
        data = urllib.parse.urlencode(fields + [(button, button)]).encode()
        status, body = fetch(base + path.split('?')[0], data)
        if status != 302:
            result = Form()
            result.feed(body)
            print(f'{what}: HTTP {status} {" ".join(result.errors)}')
    print(count)


main()
