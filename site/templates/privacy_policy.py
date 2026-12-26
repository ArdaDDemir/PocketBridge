"""The privacy policy.

Its date stands in the content files and is changed by hand, together with the text: it says when the policy changed,
not when the site was built.
"""
from html import escape

from .components import definition_list, icon


def privacy_policy(edition):
    text, policy, publisher = edition.text, edition.content["privacy_page"], edition.publisher
    sections = "".join(policy_section(edition, section) for section in policy["sections"])
    publisher_line = f'<p class="publisher">{escape(publisher["name"])}</p>' if publisher["name"] else ""
    contact = contact_box(edition) if publisher["email"] else ""
    return (
        f'<div class="wrap"><div class="page"><h1>{text(policy["title"])}</h1>'
        f'<p class="updated">{text(policy["updated"])}</p>'
        f'<div class="callout"><p>{text(policy["lead"])}</p></div>'
        f'{sections}{publisher_line}{contact}'
        f'<p class="back-row"><a class="back" href="{edition.home_link}">{icon("arrow-left")}{text(policy["back"])}</a>'
        '</p></div></div>'
    )


def policy_section(edition, section):
    """A heading and its paragraphs, and the list of permissions if the section has "lists_permissions"."""
    paragraphs = "".join(f"<p>{edition.rich_text(paragraph)}</p>" for paragraph in section["p"])
    permissions = permission_list(edition) if section.get("lists_permissions") else ""
    return f'<h2>{edition.text(section["h"])}</h2>{paragraphs}{permissions}'


def permission_list(edition):
    """The list from the home page, so that both pages always give the same reasons."""
    permissions = [(entry["perm"], entry["why"]) for entry in edition.content["privacy"]["perms"]]
    return definition_list(edition, "perms", permissions)


def contact_box(edition):
    text, policy = edition.text, edition.content["privacy_page"]
    return (
        f'<div class="callout"><h2>{text(policy["contact_title"])}</h2><p>{text(policy["contact_text"])}</p>'
        f'<p class="callout-actions"><a class="btn btn-sm" href="mailto:{escape(edition.publisher["email"])}">'
        f'{text(policy["contact_btn"])}</a></p></div>'
    )
