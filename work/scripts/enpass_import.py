#!/usr/bin/env python3
"""
Enpass to Paranoid Password Manager Import Script

This script converts Enpass JSON export to Paranoid's template and vault format.
It maps Enpass folders to tags and preserves all field data including sensitive flags.
"""

import json
import uuid
import sys
from typing import Dict, List, Any, Optional
from collections import defaultdict


def generate_id() -> str:
    """Generate a UUID-style ID for Paranoid entries"""
    return str(uuid.uuid4())


def normalize_label(label: str) -> str:
    """Normalize field labels to lowercase for consistency"""
    return label.lower().strip()


def map_enpass_type_to_paranoid(enpass_type: str) -> str:
    """Map Enpass field types to Paranoid field types"""
    type_mapping = {
        'email': 'text',
        'password': 'text',
        'url': 'url',
        'text': 'text',
        'date': 'date',
        'number': 'number',
        'phone': 'text',
        'pin': 'text',
    }
    return type_mapping.get(enpass_type, 'text')


def build_folder_map(folders: List[Dict]) -> Dict[str, str]:
    """Build a map of folder UUID to folder path (handling hierarchy)"""
    folder_map = {}

    # First pass: map UUID to folder info
    folder_info = {}
    for folder in folders:
        folder_info[folder['uuid']] = {
            'title': folder['title'],
            'parent_uuid': folder.get('parent_uuid', '')
        }

    # Second pass: build full paths
    def get_folder_path(uuid: str) -> str:
        if uuid not in folder_info:
            return ""

        info = folder_info[uuid]
        if not info['parent_uuid']:
            return info['title']

        parent_path = get_folder_path(info['parent_uuid'])
        if parent_path:
            return f"{parent_path}/{info['title']}"
        return info['title']

    for uuid in folder_info:
        folder_map[uuid] = get_folder_path(uuid)

    return folder_map


def create_field_description(field_name: str, field_type: str, sensitive: bool, is_url: bool = False) -> Dict:
    """Create a Paranoid FieldDescription object"""
    return {
        'id': generate_id(),
        'name': normalize_label(field_name),
        'type': field_type,
        'sensitive': sensitive,
        'url': is_url,
        'required': False
    }


def get_or_create_template(
    templates: Dict[str, Dict],
    category: str,
    category_name: str,
    common_fields: List[Dict]
) -> str:
    """Get existing template or create a new one for an Enpass category"""

    # Check if template already exists
    template_key = normalize_label(category_name)
    if template_key in templates:
        return templates[template_key]['id']

    # Create new template
    template_id = generate_id()
    template = {
        'id': template_id,
        'name': template_key,
        'fields': common_fields,
        'icon': None,
        'iconColor': None,
        'preferred': False
    }

    templates[template_key] = template
    return template_id


def analyze_category_fields(items: List[Dict], category: str) -> List[Dict]:
    """Analyze all items in a category to determine common fields"""
    field_freq = defaultdict(lambda: {'count': 0, 'type': None, 'sensitive': False, 'is_url': False})

    category_items = [item for item in items if item.get('category') == category]

    for item in category_items:
        if not item.get('fields'):
            continue

        for field in item['fields']:
            if field.get('deleted'):
                continue

            label = normalize_label(field['label'])
            field_freq[label]['count'] += 1

            if field_freq[label]['type'] is None:
                field_freq[label]['type'] = map_enpass_type_to_paranoid(field.get('type', 'text'))
                field_freq[label]['sensitive'] = field.get('sensitive', 0) == 1
                field_freq[label]['is_url'] = field.get('type') == 'url'

    # Create fields for labels that appear in at least 30% of items (or at least once if category is small)
    threshold = max(1, len(category_items) * 0.3)
    common_fields = []

    # Sort by frequency to get most common fields first
    sorted_fields = sorted(field_freq.items(), key=lambda x: x[1]['count'], reverse=True)

    for label, info in sorted_fields:
        if info['count'] >= threshold:
            common_fields.append(
                create_field_description(
                    label,
                    info['type'],
                    info['sensitive'],
                    info['is_url']
                )
            )

    return common_fields


def create_default_templates(items: List[Dict]) -> Dict[str, Dict]:
    """Create templates for common Enpass categories"""
    templates = {}

    # Analyze items to find all categories
    categories = set(item.get('category', 'uncategorized') for item in items)

    # Create a template for each category with common fields
    for category in categories:
        category_name = category.replace('_', ' ').title() if category != 'uncategorized' else 'Uncategorized'
        common_fields = analyze_category_fields(items, category)

        # If no common fields found, create a basic template
        if not common_fields:
            if category == 'login' or category == 'password':
                common_fields = [
                    create_field_description('url', 'url', False, True),
                    create_field_description('username', 'text', False),
                    create_field_description('password', 'text', True),
                ]
            elif category == 'note':
                common_fields = [
                    create_field_description('note', 'text', False),
                ]
            else:
                common_fields = [
                    create_field_description('name', 'text', False),
                ]

        template_id = generate_id()
        templates[normalize_label(category_name)] = {
            'id': template_id,
            'name': normalize_label(category_name),
            'fields': common_fields,
            'icon': None,
            'iconColor': None,
            'preferred': False
        }

    return templates


def convert_item_to_entry(
    item: Dict,
    templates: Dict[str, Dict],
    folder_map: Dict[str, str]
) -> Optional[Dict]:
    """Convert an Enpass item to a Paranoid VaultEntry"""

    # Skip trashed items
    if item.get('trashed', 0) == 1:
        return None

    category = item.get('category', 'uncategorized')
    category_name = category.replace('_', ' ').title() if category != 'uncategorized' else 'Uncategorized'
    template_key = normalize_label(category_name)

    if template_key not in templates:
        print(f"Warning: Template not found for category '{category_name}', skipping item: {item.get('title')}")
        return None

    template = templates[template_key]
    template_id = template['id']

    # Create the entry
    entry = {
        'id': generate_id(),
        'title': item.get('title', 'Untitled'),
        'values': {},
        'idTemplate': template_id,
        'customFields': [],
        'icon': None,
        'iconColor': None
    }

    # Build field name to ID mapping for the template
    template_field_map = {field['name']: field['id'] for field in template['fields']}

    # Process fields
    if item.get('fields'):
        for field in item['fields']:
            if field.get('deleted'):
                continue

            label = normalize_label(field['label'])
            value = str(field.get('value', ''))

            # Check if this field exists in the template
            if label in template_field_map:
                entry['values'][template_field_map[label]] = value
            else:
                # Add as custom field
                custom_field = create_field_description(
                    label,
                    map_enpass_type_to_paranoid(field.get('type', 'text')),
                    field.get('sensitive', 0) == 1,
                    field.get('type') == 'url'
                )
                entry['customFields'].append(custom_field)
                entry['values'][custom_field['id']] = value

    # Add note as a custom field if present
    if item.get('note') and item['note'].strip():
        note_field = create_field_description('note', 'text', False)
        entry['customFields'].append(note_field)
        entry['values'][note_field['id']] = item['note']

    # Add tags from folders
    if item.get('folders'):
        tags = []
        for folder_uuid in item['folders']:
            if folder_uuid in folder_map:
                tags.append(folder_map[folder_uuid])

        if tags:
            tags_field = create_field_description('tags', 'text', False)
            entry['customFields'].append(tags_field)
            entry['values'][tags_field['id']] = ', '.join(tags)

    # Add favorite flag as custom field if set
    if item.get('favorite', 0) == 1:
        fav_field = create_field_description('favorite', 'text', False)
        entry['customFields'].append(fav_field)
        entry['values'][fav_field['id']] = 'true'

    # Add archived flag as custom field if set
    if item.get('archived', 0) == 1:
        archived_field = create_field_description('archived', 'text', False)
        entry['customFields'].append(archived_field)
        entry['values'][archived_field['id']] = 'true'

    return entry


def import_enpass(enpass_file: str, templates_output: str, vault_output: str):
    """Main import function"""

    print(f"Loading Enpass export from: {enpass_file}")

    try:
        with open(enpass_file, 'r', encoding='utf-8') as f:
            enpass_data = json.load(f)
    except Exception as e:
        print(f"Error loading Enpass file: {e}")
        return False

    folders = enpass_data.get('folders', [])
    items = enpass_data.get('items', [])

    print(f"Found {len(folders)} folders and {len(items)} items")

    # Build folder map
    print("Building folder hierarchy...")
    folder_map = build_folder_map(folders)

    # Create templates
    print("Creating templates from categories...")
    templates = create_default_templates(items)
    print(f"Created {len(templates)} templates")

    # Convert items to entries
    print("Converting items to entries...")
    entries = []
    skipped = 0

    for item in items:
        entry = convert_item_to_entry(item, templates, folder_map)
        if entry:
            entries.append(entry)
        else:
            skipped += 1

    print(f"Converted {len(entries)} entries (skipped {skipped})")

    # Prepare output data
    templates_data = {
        'templates': list(templates.values())
    }

    vault_data = {
        'entries': entries
    }

    # Write templates
    print(f"Writing templates to: {templates_output}")
    with open(templates_output, 'w', encoding='utf-8') as f:
        json.dump(templates_data, f, ensure_ascii=False)

    # Write vault
    print(f"Writing vault to: {vault_output}")
    with open(vault_output, 'w', encoding='utf-8') as f:
        json.dump(vault_data, f, ensure_ascii=False)

    print("\n✓ Import completed successfully!")
    print(f"  Templates: {len(templates)}")
    print(f"  Entries: {len(entries)}")

    return True


if __name__ == '__main__':
    if len(sys.argv) < 4:
        print("Usage: enpass_import.py <enpass.json> <templates_output.json> <vault_output.json>")
        print("\nExample:")
        print("  python enpass_import.py /ramdisk/enpass.json /ramdisk/templates.json /ramdisk/vault.json")
        sys.exit(1)

    enpass_file = sys.argv[1]
    templates_output = sys.argv[2]
    vault_output = sys.argv[3]

    success = import_enpass(enpass_file, templates_output, vault_output)
    sys.exit(0 if success else 1)
