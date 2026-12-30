#!/usr/bin/env python3
"""FinaSU v2.2.2 4.19 SELinux sepolicy compat: adapt 5.1+/5.9+ policydb APIs."""
import pathlib

P = pathlib.Path("FinaSU/kernel/selinux/sepolicy.c")
t = P.read_text()


def sub1(old, new, label):
    global t
    if t.count(old) != 1:
        raise SystemExit("[!] anchor count != 1 for " + label + ": " + str(t.count(old)))
    t = t.replace(old, new, 1)
    print("[+] " + label)


# 1. remove_avtab_node: 4.19 te_avtab.htable is a flex_array.
sub1(
r"""static bool remove_avtab_node(struct policydb *db, struct avtab_node *node)
{
    int i;
    int ret;
    // https://github.com/torvalds/linux/blob/v6.1/security/selinux/ss/avtab.c#L619
    int shrink_size = sizeof(node->key.source_type) + sizeof(node->key.target_type) + sizeof(node->key.target_class) +
                      sizeof(node->key.specified);
    struct avtab removed = {};
    struct avtab_node *n;
    struct avtab_node *prev;

    ret = avtab_alloc(&removed, 1);
    if (ret < 0)
        return false;

    for (i = 0; i < db->te_avtab.nslot; i++) {
        prev = NULL;
        for (n = db->te_avtab.htable[i]; n; prev = n, n = n->next) {
            if (n != node)
                continue;

            if (prev)
                prev->next = n->next;
            else
                db->te_avtab.htable[i] = n->next;

            if (db->te_avtab.nel > 0)
                db->te_avtab.nel--;

            if (n->key.specified & AVTAB_XPERMS)
                // specified and driver are u8, perms.p holds 8 u32s
                shrink_size += sizeof(n->datum.u.xperms->specified) + sizeof(n->datum.u.xperms->driver) +
                               sizeof(n->datum.u.xperms->perms.p);
            else
                // data is u32
                shrink_size += sizeof(n->datum.u.data);
            n->next = NULL;
            removed.htable[0] = n;
            removed.nel = 1;
            avtab_destroy(&removed);
            if (db->len >= shrink_size)
                db->len -= shrink_size;
            return true;
        }
    }

    avtab_destroy(&removed);
    return false;
}""",
r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
static bool remove_avtab_node(struct policydb *db, struct avtab_node *node)
{
    int i;
    int ret;
    // https://github.com/torvalds/linux/blob/v6.1/security/selinux/ss/avtab.c#L619
    int shrink_size = sizeof(node->key.source_type) + sizeof(node->key.target_type) + sizeof(node->key.target_class) +
                      sizeof(node->key.specified);
    struct avtab removed = {};
    struct avtab_node *n;
    struct avtab_node *prev;

    ret = avtab_alloc(&removed, 1);
    if (ret < 0)
        return false;

    for (i = 0; i < db->te_avtab.nslot; i++) {
        prev = NULL;
        for (n = db->te_avtab.htable[i]; n; prev = n, n = n->next) {
            if (n != node)
                continue;

            if (prev)
                prev->next = n->next;
            else
                db->te_avtab.htable[i] = n->next;

            if (db->te_avtab.nel > 0)
                db->te_avtab.nel--;

            if (n->key.specified & AVTAB_XPERMS)
                // specified and driver are u8, perms.p holds 8 u32s
                shrink_size += sizeof(n->datum.u.xperms->specified) + sizeof(n->datum.u.xperms->driver) +
                               sizeof(n->datum.u.xperms->perms.p);
            else
                // data is u32
                shrink_size += sizeof(n->datum.u.data);
            n->next = NULL;
            removed.htable[0] = n;
            removed.nel = 1;
            avtab_destroy(&removed);
            if (db->len >= shrink_size)
                db->len -= shrink_size;
            return true;
        }
    }

    avtab_destroy(&removed);
    return false;
}
#else
static bool remove_avtab_node(struct policydb *db, struct avtab_node *node)
{
    int i;
    int ret;
    int shrink_size = sizeof(struct avtab_key) + sizeof(struct avtab_datum);
    struct avtab removed = {};
    struct avtab_node *n;
    struct avtab_node *prev;

    ret = avtab_alloc(&removed, 1);
    if (ret < 0)
        return false;

    for (i = 0; i < db->te_avtab.nslot; i++) {
        prev = NULL;
        for (n = flex_array_get_ptr(db->te_avtab.htable, i); n; prev = n, n = n->next) {
            if (n != node)
                continue;
            if (prev) {
                prev->next = n->next;
            } else {
                flex_array_put_ptr(db->te_avtab.htable, i, n->next, GFP_KERNEL | __GFP_ZERO);
            }
            if (db->te_avtab.nel > 0)
                db->te_avtab.nel--;
            if ((n->key.specified & AVTAB_XPERMS) && n->datum.u.xperms) {
                shrink_size += sizeof(u8) + sizeof(u8) + sizeof(u32) * ARRAY_SIZE(n->datum.u.xperms->perms.p);
            }
            n->next = NULL;
            flex_array_put_ptr(removed.htable, 0, n, GFP_KERNEL | __GFP_ZERO);
            removed.nel = 1;
            avtab_destroy(&removed);
            if (db->len >= shrink_size)
                db->len -= shrink_size;
            return true;
        }
    }
    avtab_destroy(&removed);
    return false;
}
#endif""",
"remove_avtab_node flex_array path",
)

# 2. add_filename_trans: 4.19 uses struct filename_trans and hashtab_insert(h,k,d).
sub1(
r"""static bool add_filename_trans(struct policydb *db, const char *s, const char *t, const char *c, const char *d,
                               const char *o)
{
    struct type_datum *src, *tgt, *def;
    struct class_datum *cls;
    struct filename_trans_key *new_key = NULL;
    int rc;

    src = symtab_search(&db->p_types, s);
    if (src == NULL) {
        pr_warn("source type %s does not exist\n", s);
        return false;
    }
    tgt = symtab_search(&db->p_types, t);
    if (tgt == NULL) {
        pr_warn("target type %s does not exist\n", t);
        return false;
    }
    cls = symtab_search(&db->p_classes, c);
    if (cls == NULL) {
        pr_warn("class %s does not exist\n", c);
        return false;
    }
    def = symtab_search(&db->p_types, d);
    if (def == NULL) {
        pr_warn("default type %s does not exist\n", d);
        return false;
    }

    struct filename_trans_key key;
    key.ttype = tgt->value;
    key.tclass = cls->value;
    key.name = (char *)o;

    struct filename_trans_datum *last = NULL;

    struct filename_trans_datum *trans = policydb_filenametr_search(db, &key);
    while (trans) {
        if (ebitmap_get_bit(&trans->stypes, src->value - 1)) {
            // Duplicate, overwrite existing data and return
            trans->otype = def->value;
            return true;
        }
        if (trans->otype == def->value)
            break;
        last = trans;
        trans = trans->next;
    }

    if (trans == NULL) {
        trans = (struct filename_trans_datum *)kcalloc(1, sizeof(*trans), GFP_KERNEL);
        if (!trans) {
            pr_err("add_filename_trans: alloc filename_trans_datum failed\n");
            goto out;
        }
        new_key = (struct filename_trans_key *)kzalloc(sizeof(*new_key), GFP_KERNEL);
        if (!new_key) {
            pr_err("add_filename_trans: alloc filename_trans_key failed\n");
            goto free_trans;
        }
        *new_key = key;
        new_key->name = kstrdup(key.name, GFP_KERNEL);
        if (!new_key->name) {
            pr_err("add_filename_trans: kstrdup name failed\n");
            goto free_key;
        }
        trans->next = last;
        trans->otype = def->value;
        rc = hashtab_insert(&db->filename_trans, new_key, trans, filenametr_key_params);
        if (rc) {
            pr_err("add_filename_trans: hashtab_insert failed: %d\n", rc);
            goto free_name;
        }
    }

    db->compat_filename_trans_count++;
    return ebitmap_set_bit(&trans->stypes, src->value - 1, 1) == 0;

free_name:
    kfree(new_key->name);
free_key:
    kfree(new_key);
free_trans:
    kfree(trans);
out:
    return false;
}""",
r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 7, 0)
static bool add_filename_trans(struct policydb *db, const char *s, const char *t, const char *c, const char *d,
                               const char *o)
{
    struct type_datum *src, *tgt, *def;
    struct class_datum *cls;
    struct filename_trans_key *new_key = NULL;
    int rc;

    src = symtab_search(&db->p_types, s);
    if (src == NULL) {
        pr_warn("source type %s does not exist\n", s);
        return false;
    }
    tgt = symtab_search(&db->p_types, t);
    if (tgt == NULL) {
        pr_warn("target type %s does not exist\n", t);
        return false;
    }
    cls = symtab_search(&db->p_classes, c);
    if (cls == NULL) {
        pr_warn("class %s does not exist\n", c);
        return false;
    }
    def = symtab_search(&db->p_types, d);
    if (def == NULL) {
        pr_warn("default type %s does not exist\n", d);
        return false;
    }

    struct filename_trans_key key;
    key.ttype = tgt->value;
    key.tclass = cls->value;
    key.name = (char *)o;

    struct filename_trans_datum *last = NULL;

    struct filename_trans_datum *trans = policydb_filenametr_search(db, &key);
    while (trans) {
        if (ebitmap_get_bit(&trans->stypes, src->value - 1)) {
            // Duplicate, overwrite existing data and return
            trans->otype = def->value;
            return true;
        }
        if (trans->otype == def->value)
            break;
        last = trans;
        trans = trans->next;
    }

    if (trans == NULL) {
        trans = (struct filename_trans_datum *)kcalloc(1, sizeof(*trans), GFP_KERNEL);
        if (!trans) {
            pr_err("add_filename_trans: alloc filename_trans_datum failed\n");
            goto out;
        }
        new_key = (struct filename_trans_key *)kzalloc(sizeof(*new_key), GFP_KERNEL);
        if (!new_key) {
            pr_err("add_filename_trans: alloc filename_trans_key failed\n");
            goto free_trans;
        }
        *new_key = key;
        new_key->name = kstrdup(key.name, GFP_KERNEL);
        if (!new_key->name) {
            pr_err("add_filename_trans: kstrdup name failed\n");
            goto free_key;
        }
        trans->next = last;
        trans->otype = def->value;
        rc = hashtab_insert(&db->filename_trans, new_key, trans, filenametr_key_params);
        if (rc) {
            pr_err("add_filename_trans: hashtab_insert failed: %d\n", rc);
            goto free_name;
        }
    }

    db->compat_filename_trans_count++;
    return ebitmap_set_bit(&trans->stypes, src->value - 1, 1) == 0;

free_name:
    kfree(new_key->name);
free_key:
    kfree(new_key);
free_trans:
    kfree(trans);
out:
    return false;
}
#else
static bool add_filename_trans(struct policydb *db, const char *s, const char *t, const char *c, const char *d,
                               const char *o)
{
    struct type_datum *src, *tgt, *def;
    struct class_datum *cls;

    src = symtab_search(&db->p_types, s);
    if (src == NULL) {
        pr_warn("source type %s does not exist\n", s);
        return false;
    }
    tgt = symtab_search(&db->p_types, t);
    if (tgt == NULL) {
        pr_warn("target type %s does not exist\n", t);
        return false;
    }
    cls = symtab_search(&db->p_classes, c);
    if (cls == NULL) {
        pr_warn("class %s does not exist\n", c);
        return false;
    }
    def = symtab_search(&db->p_types, d);
    if (def == NULL) {
        pr_warn("default type %s does not exist\n", d);
        return false;
    }

    struct filename_trans key;
    key.ttype = tgt->value;
    key.tclass = cls->value;
    key.name = (char *)o;

    struct filename_trans_datum *trans = hashtab_search(db->filename_trans, &key);
    if (trans == NULL) {
        trans = (struct filename_trans_datum *)kcalloc(1, sizeof(*trans), GFP_KERNEL);
        if (!trans) {
            pr_err("add_filename_trans: Failed to alloc datum\n");
            return false;
        }
        struct filename_trans *new_key = (struct filename_trans *)kzalloc(sizeof(*new_key), GFP_KERNEL);
        if (!new_key) {
            pr_err("add_filename_trans: Failed to alloc new_key\n");
            kfree(trans);
            return false;
        }
        *new_key = key;
        new_key->name = kstrdup(key.name, GFP_KERNEL);
        if (!new_key->name) {
            pr_err("add_filename_trans: Failed to dup name\n");
            kfree(new_key);
            kfree(trans);
            return false;
        }
        trans->otype = def->value;
        hashtab_insert(db->filename_trans, new_key, trans);
    }

    return ebitmap_set_bit(&db->filename_trans_ttypes, src->value - 1, 1) == 0;
}
#endif""",
"add_filename_trans 4.19 path",
)

# 3. add_type: 4.19 uses flex_array for type_attr_map_array / type_val_to_struct_array / sym_val_to_name.
sub1(
r"""static bool add_type(struct policydb *db, const char *type_name, bool attr)
{
    struct type_datum *type = symtab_search(&db->p_types, type_name);
    if (type) {
        pr_warn("Type %s already exists\n", type_name);
        return true;
    }

    u32 value = ++db->p_types.nprim;
    type = (struct type_datum *)kzalloc(sizeof(struct type_datum), GFP_KERNEL);
    if (!type) {
        pr_err("add_type: alloc type_datum failed.\n");
        return false;
    }

    type->primary = 1;
    type->value = value;
    type->attribute = attr;

    char *key = kstrdup(type_name, GFP_KERNEL);
    if (!key) {
        pr_err("add_type: alloc key failed.\n");
        return false;
    }

    if (symtab_insert(&db->p_types, key, type)) {
        pr_err("add_type: insert symtab failed.\n");
        return false;
    }

    struct ebitmap *new_type_attr_map_array =
        ksu_kvrealloc(db->type_attr_map_array, value * sizeof(struct ebitmap), (value - 1) * sizeof(struct ebitmap));

    if (!new_type_attr_map_array) {
        pr_err("add_type: alloc type_attr_map_array failed\n");
        return false;
    }

    struct type_datum **new_type_val_to_struct = ksu_kvrealloc(
        db->type_val_to_struct, sizeof(*db->type_val_to_struct) * value, sizeof(*db->type_val_to_struct) * (value - 1));

    if (!new_type_val_to_struct) {
        pr_err("add_type: alloc type_val_to_struct failed\n");
        return false;
    }

    char **new_val_to_name_types =
        ksu_kvrealloc(db->sym_val_to_name[SYM_TYPES], sizeof(char *) * value, sizeof(char *) * (value - 1));
    if (!new_val_to_name_types) {
        pr_err("add_type: alloc val_to_name failed\n");
        return false;
    }

    db->type_attr_map_array = new_type_attr_map_array;
    ebitmap_init(&db->type_attr_map_array[value - 1]);
    ebitmap_set_bit(&db->type_attr_map_array[value - 1], value - 1, 1);

    db->type_val_to_struct = new_type_val_to_struct;
    db->type_val_to_struct[value - 1] = type;

    db->sym_val_to_name[SYM_TYPES] = new_val_to_name_types;
    db->sym_val_to_name[SYM_TYPES][value - 1] = key;

    int i;
    for (i = 0; i < db->p_roles.nprim; ++i) {
        ebitmap_set_bit(&db->role_val_to_struct[i]->types, value - 1, 1);
    }

#ifdef KSU_SUSFS_HAS_TYPE_REGISTRATION
    susfs_add_sus_type(type_name, type->value);
#endif
    return true;
}""",
r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
static bool add_type(struct policydb *db, const char *type_name, bool attr)
{
    struct type_datum *type = symtab_search(&db->p_types, type_name);
    if (type) {
        pr_warn("Type %s already exists\n", type_name);
        return true;
    }

    u32 value = ++db->p_types.nprim;
    type = (struct type_datum *)kzalloc(sizeof(struct type_datum), GFP_KERNEL);
    if (!type) {
        pr_err("add_type: alloc type_datum failed.\n");
        return false;
    }

    type->primary = 1;
    type->value = value;
    type->attribute = attr;

    char *key = kstrdup(type_name, GFP_KERNEL);
    if (!key) {
        pr_err("add_type: alloc key failed.\n");
        return false;
    }

    if (symtab_insert(&db->p_types, key, type)) {
        pr_err("add_type: insert symtab failed.\n");
        return false;
    }

    struct ebitmap *new_type_attr_map_array =
        ksu_kvrealloc(db->type_attr_map_array, value * sizeof(struct ebitmap), (value - 1) * sizeof(struct ebitmap));

    if (!new_type_attr_map_array) {
        pr_err("add_type: alloc type_attr_map_array failed\n");
        return false;
    }

    struct type_datum **new_type_val_to_struct = ksu_kvrealloc(
        db->type_val_to_struct, sizeof(*db->type_val_to_struct) * value, sizeof(*db->type_val_to_struct) * (value - 1));

    if (!new_type_val_to_struct) {
        pr_err("add_type: alloc type_val_to_struct failed\n");
        return false;
    }

    char **new_val_to_name_types =
        ksu_kvrealloc(db->sym_val_to_name[SYM_TYPES], sizeof(char *) * value, sizeof(char *) * (value - 1));
    if (!new_val_to_name_types) {
        pr_err("add_type: alloc val_to_name failed\n");
        return false;
    }

    db->type_attr_map_array = new_type_attr_map_array;
    ebitmap_init(&db->type_attr_map_array[value - 1]);
    ebitmap_set_bit(&db->type_attr_map_array[value - 1], value - 1, 1);

    db->type_val_to_struct = new_type_val_to_struct;
    db->type_val_to_struct[value - 1] = type;

    db->sym_val_to_name[SYM_TYPES] = new_val_to_name_types;
    db->sym_val_to_name[SYM_TYPES][value - 1] = key;

    int i;
    for (i = 0; i < db->p_roles.nprim; ++i) {
        ebitmap_set_bit(&db->role_val_to_struct[i]->types, value - 1, 1);
    }

#ifdef KSU_SUSFS_HAS_TYPE_REGISTRATION
    susfs_add_sus_type(type_name, type->value);
#endif
    return true;
}
#else
static bool add_type(struct policydb *db, const char *type_name, bool attr)
{
    struct type_datum *type = symtab_search(&db->p_types, type_name);
    if (type) {
        pr_warn("Type %s already exists\n", type_name);
        return true;
    }

    u32 value = ++db->p_types.nprim;
    type = (struct type_datum *)kzalloc(sizeof(struct type_datum), GFP_KERNEL);
    if (!type) {
        pr_err("add_type: alloc type_datum failed.\n");
        return false;
    }

    type->primary = 1;
    type->value = value;
    type->attribute = attr;

    char *key = kstrdup(type_name, GFP_KERNEL);
    if (!key) {
        pr_err("add_type: alloc key failed.\n");
        kfree(type);
        return false;
    }

    if (symtab_insert(&db->p_types, key, type)) {
        pr_err("add_type: insert symtab failed.\n");
        kfree(key);
        kfree(type);
        return false;
    }

    struct flex_array *new_type_attr_map_array =
        flex_array_alloc(sizeof(struct ebitmap), db->p_types.nprim, GFP_KERNEL | __GFP_ZERO);
    struct flex_array *new_type_val_to_struct =
        flex_array_alloc(sizeof(struct type_datum *), db->p_types.nprim, GFP_KERNEL | __GFP_ZERO);
    struct flex_array *new_val_to_name_types =
        flex_array_alloc(sizeof(char *), db->symtab[SYM_TYPES].nprim, GFP_KERNEL | __GFP_ZERO);

    if (!new_type_attr_map_array || !new_type_val_to_struct || !new_val_to_name_types) {
        pr_err("add_type: alloc flex arrays failed\n");
        return false;
    }

    if (flex_array_prealloc(new_type_attr_map_array, 0, db->p_types.nprim, GFP_KERNEL | __GFP_ZERO) ||
        flex_array_prealloc(new_type_val_to_struct, 0, db->p_types.nprim, GFP_KERNEL | __GFP_ZERO) ||
        flex_array_prealloc(new_val_to_name_types, 0, db->symtab[SYM_TYPES].nprim, GFP_KERNEL | __GFP_ZERO)) {
        pr_err("add_type: prealloc flex arrays failed\n");
        return false;
    }

    int j;
    void *old_elem;
    for (j = 0; j < db->type_attr_map_array->total_nr_elements; j++) {
        old_elem = flex_array_get(db->type_attr_map_array, j);
        if (old_elem)
            flex_array_put(new_type_attr_map_array, j, old_elem, GFP_KERNEL | __GFP_ZERO);
    }
    for (j = 0; j < db->type_val_to_struct_array->total_nr_elements; j++) {
        old_elem = flex_array_get_ptr(db->type_val_to_struct_array, j);
        if (old_elem)
            flex_array_put_ptr(new_type_val_to_struct, j, old_elem, GFP_KERNEL | __GFP_ZERO);
    }
    for (j = 0; j < db->symtab[SYM_TYPES].nprim; j++) {
        old_elem = flex_array_get_ptr(db->sym_val_to_name[SYM_TYPES], j);
        if (old_elem)
            flex_array_put_ptr(new_val_to_name_types, j, old_elem, GFP_KERNEL | __GFP_ZERO);
    }

    struct flex_array *old_fa;
    old_fa = db->type_attr_map_array;
    db->type_attr_map_array = new_type_attr_map_array;
    if (old_fa)
        flex_array_free(old_fa);
    ebitmap_init(flex_array_get(db->type_attr_map_array, value - 1));
    ebitmap_set_bit(flex_array_get(db->type_attr_map_array, value - 1), value - 1, 1);

    old_fa = db->type_val_to_struct_array;
    db->type_val_to_struct_array = new_type_val_to_struct;
    if (old_fa)
        flex_array_free(old_fa);
    flex_array_put_ptr(db->type_val_to_struct_array, value - 1, type, GFP_KERNEL | __GFP_ZERO);

    old_fa = db->sym_val_to_name[SYM_TYPES];
    db->sym_val_to_name[SYM_TYPES] = new_val_to_name_types;
    if (old_fa)
        flex_array_free(old_fa);
    flex_array_put_ptr(db->sym_val_to_name[SYM_TYPES], value - 1, key, GFP_KERNEL | __GFP_ZERO);

    int i;
    for (i = 0; i < db->p_roles.nprim; ++i) {
        ebitmap_set_bit(&db->role_val_to_struct[i]->types, value - 1, 1);
    }
#ifdef KSU_SUSFS_HAS_TYPE_REGISTRATION
    susfs_add_sus_type(type_name, type->value);
#endif
    return true;
}
#endif""",
"add_type flex_array path",
)

# 4. add_typeattribute_raw: flex_array_get on < 5.1.
sub1(
    "    struct ebitmap *sattr = &db->type_attr_map_array[type->value - 1];",
    r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
    struct ebitmap *sattr = &db->type_attr_map_array[type->value - 1];
#else
    struct ebitmap *sattr = flex_array_get(db->type_attr_map_array, type->value - 1);
#endif""",
    "add_typeattribute_raw flex_array path",
)

# 5. sym_prefix_names_match: sym_val_to_name is flex_array on < 5.1.
sub1(
r"""static bool sym_prefix_names_match(const struct policydb *db, const struct policydb *orig_db, unsigned int sym_num,
                                   u32 count)
{
    char *const *live_names = db->sym_val_to_name[sym_num];
    char *const *orig_names = orig_db->sym_val_to_name[sym_num];
    u32 i;

    if (!count)
        return true;
    if (!live_names || !orig_names)
        return false;
    for (i = 0; i < count; i++) {
        if (!live_names[i] || !orig_names[i]) {
            if (live_names[i] != orig_names[i])
                return false;
            continue;
        }
        if (strcmp(live_names[i], orig_names[i]) != 0)
            return false;
    }
    return true;
}""",
r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
static bool sym_prefix_names_match(const struct policydb *db, const struct policydb *orig_db, unsigned int sym_num,
                                   u32 count)
{
    char *const *live_names = db->sym_val_to_name[sym_num];
    char *const *orig_names = orig_db->sym_val_to_name[sym_num];
    u32 i;

    if (!count)
        return true;
    if (!live_names || !orig_names)
        return false;
    for (i = 0; i < count; i++) {
        if (!live_names[i] || !orig_names[i]) {
            if (live_names[i] != orig_names[i])
                return false;
            continue;
        }
        if (strcmp(live_names[i], orig_names[i]) != 0)
            return false;
    }
    return true;
}
#else
static bool sym_prefix_names_match(const struct policydb *db, const struct policydb *orig_db, unsigned int sym_num,
                                   u32 count)
{
    u32 i;
    if (!count)
        return true;
    for (i = 0; i < count; i++) {
        const char *live = flex_array_get_ptr(db->sym_val_to_name[sym_num], i);
        const char *orig = flex_array_get_ptr(orig_db->sym_val_to_name[sym_num], i);
        if (!live || !orig) {
            if (live != orig)
                return false;
            continue;
        }
        if (strcmp(live, orig) != 0)
            return false;
    }
    return true;
}
#endif""",
    "sym_prefix_names_match flex_array path",
)

# 6. policydb_original_prefix_matches: 4.19 has no type_val_to_struct field.
sub1(
r"""    if (!db->type_val_to_struct || !orig_db->type_val_to_struct)
        return false;
    for (i = 0; i < orig_types; i++) {
        const struct type_datum *lt = db->type_val_to_struct[i];
        const struct type_datum *ot = orig_db->type_val_to_struct[i];

        if (!lt || !ot) {
            if (lt != ot)
                return false;
            continue;
        }
        if (lt->value != ot->value || lt->attribute != ot->attribute || lt->primary != ot->primary)
            return false;
    }""",
r"""#if LINUX_VERSION_CODE >= KERNEL_VERSION(5, 1, 0)
    if (!db->type_val_to_struct || !orig_db->type_val_to_struct)
        return false;
    for (i = 0; i < orig_types; i++) {
        const struct type_datum *lt = db->type_val_to_struct[i];
        const struct type_datum *ot = orig_db->type_val_to_struct[i];

        if (!lt || !ot) {
            if (lt != ot)
                return false;
            continue;
        }
        if (lt->value != ot->value || lt->attribute != ot->attribute || lt->primary != ot->primary)
            return false;
    }
#endif""",
    "policydb_original_prefix_matches guard",
)

P.write_text(t)
print("[+] FinaSU sepolicy.c 4.19 compat applied")
