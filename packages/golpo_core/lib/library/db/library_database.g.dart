// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'library_database.dart';

// ignore_for_file: type=lint
class $ItemsTable extends Items with TableInfo<$ItemsTable, Item> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<ItemKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<ItemKind>($ItemsTable.$converterkind);
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleNormalizedMeta = const VerificationMeta(
    'titleNormalized',
  );
  @override
  late final GeneratedColumn<String> titleNormalized = GeneratedColumn<String>(
    'title_normalized',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverPathMeta = const VerificationMeta(
    'coverPath',
  );
  @override
  late final GeneratedColumn<String> coverPath = GeneratedColumn<String>(
    'cover_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceUrlMeta = const VerificationMeta(
    'sourceUrl',
  );
  @override
  late final GeneratedColumn<String> sourceUrl = GeneratedColumn<String>(
    'source_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentHashMeta = const VerificationMeta(
    'contentHash',
  );
  @override
  late final GeneratedColumn<String> contentHash = GeneratedColumn<String>(
    'content_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorNormalizedMeta = const VerificationMeta(
    'authorNormalized',
  );
  @override
  late final GeneratedColumn<String> authorNormalized = GeneratedColumn<String>(
    'author_normalized',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    parentId,
    sortOrder,
    title,
    titleNormalized,
    author,
    coverPath,
    sourceId,
    sourceUrl,
    contentHash,
    addedAt,
    authorNormalized,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'items';
  @override
  VerificationContext validateIntegrity(
    Insertable<Item> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('title_normalized')) {
      context.handle(
        _titleNormalizedMeta,
        titleNormalized.isAcceptableOrUnknown(
          data['title_normalized']!,
          _titleNormalizedMeta,
        ),
      );
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('cover_path')) {
      context.handle(
        _coverPathMeta,
        coverPath.isAcceptableOrUnknown(data['cover_path']!, _coverPathMeta),
      );
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    }
    if (data.containsKey('source_url')) {
      context.handle(
        _sourceUrlMeta,
        sourceUrl.isAcceptableOrUnknown(data['source_url']!, _sourceUrlMeta),
      );
    }
    if (data.containsKey('content_hash')) {
      context.handle(
        _contentHashMeta,
        contentHash.isAcceptableOrUnknown(
          data['content_hash']!,
          _contentHashMeta,
        ),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('author_normalized')) {
      context.handle(
        _authorNormalizedMeta,
        authorNormalized.isAcceptableOrUnknown(
          data['author_normalized']!,
          _authorNormalizedMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Item map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Item(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: $ItemsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      titleNormalized: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_normalized'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      ),
      coverPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_path'],
      ),
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      ),
      sourceUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_url'],
      ),
      contentHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_hash'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
      authorNormalized: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_normalized'],
      )!,
    );
  }

  @override
  $ItemsTable createAlias(String alias) {
    return $ItemsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ItemKind, String, String> $converterkind =
      const EnumNameConverter<ItemKind>(ItemKind.values);
}

class Item extends DataClass implements Insertable<Item> {
  /// UUID.
  final String id;

  /// Book or folder.
  final ItemKind kind;

  /// Containing folder; null at the library root. Deleting a folder removes
  /// everything inside it.
  final String? parentId;

  /// Position among siblings (manual order).
  final int sortOrder;

  /// Display title.
  final String title;

  /// Lower-cased, diacritic-free title used for search and sorting.
  final String titleNormalized;

  /// Author, books only.
  final String? author;

  /// Cover image path relative to the storage root.
  final String? coverPath;

  /// Plugin or import source label.
  final String? sourceId;

  /// Where the book was downloaded from, if it was.
  final String? sourceUrl;

  /// Content hash used for duplicate detection and backup restore.
  final String? contentHash;

  /// When the item entered the library.
  final DateTime addedAt;

  /// Lower-cased, diacritic-free author used for search (schema v3); empty
  /// for folders and books without an author.
  final String authorNormalized;
  const Item({
    required this.id,
    required this.kind,
    this.parentId,
    required this.sortOrder,
    required this.title,
    required this.titleNormalized,
    this.author,
    this.coverPath,
    this.sourceId,
    this.sourceUrl,
    this.contentHash,
    required this.addedAt,
    required this.authorNormalized,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['kind'] = Variable<String>($ItemsTable.$converterkind.toSql(kind));
    }
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['title'] = Variable<String>(title);
    map['title_normalized'] = Variable<String>(titleNormalized);
    if (!nullToAbsent || author != null) {
      map['author'] = Variable<String>(author);
    }
    if (!nullToAbsent || coverPath != null) {
      map['cover_path'] = Variable<String>(coverPath);
    }
    if (!nullToAbsent || sourceId != null) {
      map['source_id'] = Variable<String>(sourceId);
    }
    if (!nullToAbsent || sourceUrl != null) {
      map['source_url'] = Variable<String>(sourceUrl);
    }
    if (!nullToAbsent || contentHash != null) {
      map['content_hash'] = Variable<String>(contentHash);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    map['author_normalized'] = Variable<String>(authorNormalized);
    return map;
  }

  ItemsCompanion toCompanion(bool nullToAbsent) {
    return ItemsCompanion(
      id: Value(id),
      kind: Value(kind),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      sortOrder: Value(sortOrder),
      title: Value(title),
      titleNormalized: Value(titleNormalized),
      author: author == null && nullToAbsent
          ? const Value.absent()
          : Value(author),
      coverPath: coverPath == null && nullToAbsent
          ? const Value.absent()
          : Value(coverPath),
      sourceId: sourceId == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceId),
      sourceUrl: sourceUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceUrl),
      contentHash: contentHash == null && nullToAbsent
          ? const Value.absent()
          : Value(contentHash),
      addedAt: Value(addedAt),
      authorNormalized: Value(authorNormalized),
    );
  }

  factory Item.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Item(
      id: serializer.fromJson<String>(json['id']),
      kind: $ItemsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      parentId: serializer.fromJson<String?>(json['parentId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      title: serializer.fromJson<String>(json['title']),
      titleNormalized: serializer.fromJson<String>(json['titleNormalized']),
      author: serializer.fromJson<String?>(json['author']),
      coverPath: serializer.fromJson<String?>(json['coverPath']),
      sourceId: serializer.fromJson<String?>(json['sourceId']),
      sourceUrl: serializer.fromJson<String?>(json['sourceUrl']),
      contentHash: serializer.fromJson<String?>(json['contentHash']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
      authorNormalized: serializer.fromJson<String>(json['authorNormalized']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(
        $ItemsTable.$converterkind.toJson(kind),
      ),
      'parentId': serializer.toJson<String?>(parentId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'title': serializer.toJson<String>(title),
      'titleNormalized': serializer.toJson<String>(titleNormalized),
      'author': serializer.toJson<String?>(author),
      'coverPath': serializer.toJson<String?>(coverPath),
      'sourceId': serializer.toJson<String?>(sourceId),
      'sourceUrl': serializer.toJson<String?>(sourceUrl),
      'contentHash': serializer.toJson<String?>(contentHash),
      'addedAt': serializer.toJson<DateTime>(addedAt),
      'authorNormalized': serializer.toJson<String>(authorNormalized),
    };
  }

  Item copyWith({
    String? id,
    ItemKind? kind,
    Value<String?> parentId = const Value.absent(),
    int? sortOrder,
    String? title,
    String? titleNormalized,
    Value<String?> author = const Value.absent(),
    Value<String?> coverPath = const Value.absent(),
    Value<String?> sourceId = const Value.absent(),
    Value<String?> sourceUrl = const Value.absent(),
    Value<String?> contentHash = const Value.absent(),
    DateTime? addedAt,
    String? authorNormalized,
  }) => Item(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    parentId: parentId.present ? parentId.value : this.parentId,
    sortOrder: sortOrder ?? this.sortOrder,
    title: title ?? this.title,
    titleNormalized: titleNormalized ?? this.titleNormalized,
    author: author.present ? author.value : this.author,
    coverPath: coverPath.present ? coverPath.value : this.coverPath,
    sourceId: sourceId.present ? sourceId.value : this.sourceId,
    sourceUrl: sourceUrl.present ? sourceUrl.value : this.sourceUrl,
    contentHash: contentHash.present ? contentHash.value : this.contentHash,
    addedAt: addedAt ?? this.addedAt,
    authorNormalized: authorNormalized ?? this.authorNormalized,
  );
  Item copyWithCompanion(ItemsCompanion data) {
    return Item(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      title: data.title.present ? data.title.value : this.title,
      titleNormalized: data.titleNormalized.present
          ? data.titleNormalized.value
          : this.titleNormalized,
      author: data.author.present ? data.author.value : this.author,
      coverPath: data.coverPath.present ? data.coverPath.value : this.coverPath,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      sourceUrl: data.sourceUrl.present ? data.sourceUrl.value : this.sourceUrl,
      contentHash: data.contentHash.present
          ? data.contentHash.value
          : this.contentHash,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      authorNormalized: data.authorNormalized.present
          ? data.authorNormalized.value
          : this.authorNormalized,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Item(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('title: $title, ')
          ..write('titleNormalized: $titleNormalized, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceId: $sourceId, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('contentHash: $contentHash, ')
          ..write('addedAt: $addedAt, ')
          ..write('authorNormalized: $authorNormalized')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    parentId,
    sortOrder,
    title,
    titleNormalized,
    author,
    coverPath,
    sourceId,
    sourceUrl,
    contentHash,
    addedAt,
    authorNormalized,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Item &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.parentId == this.parentId &&
          other.sortOrder == this.sortOrder &&
          other.title == this.title &&
          other.titleNormalized == this.titleNormalized &&
          other.author == this.author &&
          other.coverPath == this.coverPath &&
          other.sourceId == this.sourceId &&
          other.sourceUrl == this.sourceUrl &&
          other.contentHash == this.contentHash &&
          other.addedAt == this.addedAt &&
          other.authorNormalized == this.authorNormalized);
}

class ItemsCompanion extends UpdateCompanion<Item> {
  final Value<String> id;
  final Value<ItemKind> kind;
  final Value<String?> parentId;
  final Value<int> sortOrder;
  final Value<String> title;
  final Value<String> titleNormalized;
  final Value<String?> author;
  final Value<String?> coverPath;
  final Value<String?> sourceId;
  final Value<String?> sourceUrl;
  final Value<String?> contentHash;
  final Value<DateTime> addedAt;
  final Value<String> authorNormalized;
  final Value<int> rowid;
  const ItemsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.title = const Value.absent(),
    this.titleNormalized = const Value.absent(),
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.sourceUrl = const Value.absent(),
    this.contentHash = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.authorNormalized = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ItemsCompanion.insert({
    required String id,
    required ItemKind kind,
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    required String title,
    this.titleNormalized = const Value.absent(),
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.sourceUrl = const Value.absent(),
    this.contentHash = const Value.absent(),
    required DateTime addedAt,
    this.authorNormalized = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       title = Value(title),
       addedAt = Value(addedAt);
  static Insertable<Item> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? parentId,
    Expression<int>? sortOrder,
    Expression<String>? title,
    Expression<String>? titleNormalized,
    Expression<String>? author,
    Expression<String>? coverPath,
    Expression<String>? sourceId,
    Expression<String>? sourceUrl,
    Expression<String>? contentHash,
    Expression<DateTime>? addedAt,
    Expression<String>? authorNormalized,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (parentId != null) 'parent_id': parentId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (title != null) 'title': title,
      if (titleNormalized != null) 'title_normalized': titleNormalized,
      if (author != null) 'author': author,
      if (coverPath != null) 'cover_path': coverPath,
      if (sourceId != null) 'source_id': sourceId,
      if (sourceUrl != null) 'source_url': sourceUrl,
      if (contentHash != null) 'content_hash': contentHash,
      if (addedAt != null) 'added_at': addedAt,
      if (authorNormalized != null) 'author_normalized': authorNormalized,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ItemsCompanion copyWith({
    Value<String>? id,
    Value<ItemKind>? kind,
    Value<String?>? parentId,
    Value<int>? sortOrder,
    Value<String>? title,
    Value<String>? titleNormalized,
    Value<String?>? author,
    Value<String?>? coverPath,
    Value<String?>? sourceId,
    Value<String?>? sourceUrl,
    Value<String?>? contentHash,
    Value<DateTime>? addedAt,
    Value<String>? authorNormalized,
    Value<int>? rowid,
  }) {
    return ItemsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      parentId: parentId ?? this.parentId,
      sortOrder: sortOrder ?? this.sortOrder,
      title: title ?? this.title,
      titleNormalized: titleNormalized ?? this.titleNormalized,
      author: author ?? this.author,
      coverPath: coverPath ?? this.coverPath,
      sourceId: sourceId ?? this.sourceId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      contentHash: contentHash ?? this.contentHash,
      addedAt: addedAt ?? this.addedAt,
      authorNormalized: authorNormalized ?? this.authorNormalized,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $ItemsTable.$converterkind.toSql(kind.value),
      );
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (titleNormalized.present) {
      map['title_normalized'] = Variable<String>(titleNormalized.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (coverPath.present) {
      map['cover_path'] = Variable<String>(coverPath.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (sourceUrl.present) {
      map['source_url'] = Variable<String>(sourceUrl.value);
    }
    if (contentHash.present) {
      map['content_hash'] = Variable<String>(contentHash.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (authorNormalized.present) {
      map['author_normalized'] = Variable<String>(authorNormalized.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ItemsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('title: $title, ')
          ..write('titleNormalized: $titleNormalized, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceId: $sourceId, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('contentHash: $contentHash, ')
          ..write('addedAt: $addedAt, ')
          ..write('authorNormalized: $authorNormalized, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BookPartsTable extends BookParts
    with TableInfo<$BookPartsTable, BookPart> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BookPartsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _partIndexMeta = const VerificationMeta(
    'partIndex',
  );
  @override
  late final GeneratedColumn<int> partIndex = GeneratedColumn<int>(
    'part_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relativePathMeta = const VerificationMeta(
    'relativePath',
  );
  @override
  late final GeneratedColumn<String> relativePath = GeneratedColumn<String>(
    'relative_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _documentUriMeta = const VerificationMeta(
    'documentUri',
  );
  @override
  late final GeneratedColumn<String> documentUri = GeneratedColumn<String>(
    'document_uri',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _grantUriMeta = const VerificationMeta(
    'grantUri',
  );
  @override
  late final GeneratedColumn<String> grantUri = GeneratedColumn<String>(
    'grant_uri',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modifiedAtMsMeta = const VerificationMeta(
    'modifiedAtMs',
  );
  @override
  late final GeneratedColumn<int> modifiedAtMs = GeneratedColumn<int>(
    'modified_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bookId,
    partIndex,
    relativePath,
    durationMs,
    sizeBytes,
    documentUri,
    grantUri,
    displayName,
    modifiedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'book_parts';
  @override
  VerificationContext validateIntegrity(
    Insertable<BookPart> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('part_index')) {
      context.handle(
        _partIndexMeta,
        partIndex.isAcceptableOrUnknown(data['part_index']!, _partIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_partIndexMeta);
    }
    if (data.containsKey('relative_path')) {
      context.handle(
        _relativePathMeta,
        relativePath.isAcceptableOrUnknown(
          data['relative_path']!,
          _relativePathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_relativePathMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    }
    if (data.containsKey('document_uri')) {
      context.handle(
        _documentUriMeta,
        documentUri.isAcceptableOrUnknown(
          data['document_uri']!,
          _documentUriMeta,
        ),
      );
    }
    if (data.containsKey('grant_uri')) {
      context.handle(
        _grantUriMeta,
        grantUri.isAcceptableOrUnknown(data['grant_uri']!, _grantUriMeta),
      );
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    }
    if (data.containsKey('modified_at_ms')) {
      context.handle(
        _modifiedAtMsMeta,
        modifiedAtMs.isAcceptableOrUnknown(
          data['modified_at_ms']!,
          _modifiedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {bookId, partIndex},
  ];
  @override
  BookPart map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BookPart(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      partIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}part_index'],
      )!,
      relativePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relative_path'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      documentUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_uri'],
      ),
      grantUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}grant_uri'],
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      ),
      modifiedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}modified_at_ms'],
      ),
    );
  }

  @override
  $BookPartsTable createAlias(String alias) {
    return $BookPartsTable(attachedDatabase, alias);
  }
}

class BookPart extends DataClass implements Insertable<BookPart> {
  /// UUID.
  final String id;

  /// Owning book.
  final String bookId;

  /// Zero-based order within the book.
  final int partIndex;

  /// File path relative to the book's directory.
  final String relativePath;

  /// Duration in milliseconds.
  final int durationMs;

  /// Size in bytes.
  final int sizeBytes;

  /// Document reference of a linked file (Android document URI); null for a
  /// part copied into Golpo's storage. Non-null means the part is linked and
  /// [relativePath] is its display path inside the link.
  final String? documentUri;

  /// The persisted grant that covers [documentUri]: the document itself for
  /// a picked file, the tree for a folder.
  final String? grantUri;

  /// File name shown for a linked part.
  final String? displayName;

  /// Last-modified time of the linked document, epoch milliseconds.
  final int? modifiedAtMs;
  const BookPart({
    required this.id,
    required this.bookId,
    required this.partIndex,
    required this.relativePath,
    required this.durationMs,
    required this.sizeBytes,
    this.documentUri,
    this.grantUri,
    this.displayName,
    this.modifiedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['book_id'] = Variable<String>(bookId);
    map['part_index'] = Variable<int>(partIndex);
    map['relative_path'] = Variable<String>(relativePath);
    map['duration_ms'] = Variable<int>(durationMs);
    map['size_bytes'] = Variable<int>(sizeBytes);
    if (!nullToAbsent || documentUri != null) {
      map['document_uri'] = Variable<String>(documentUri);
    }
    if (!nullToAbsent || grantUri != null) {
      map['grant_uri'] = Variable<String>(grantUri);
    }
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    if (!nullToAbsent || modifiedAtMs != null) {
      map['modified_at_ms'] = Variable<int>(modifiedAtMs);
    }
    return map;
  }

  BookPartsCompanion toCompanion(bool nullToAbsent) {
    return BookPartsCompanion(
      id: Value(id),
      bookId: Value(bookId),
      partIndex: Value(partIndex),
      relativePath: Value(relativePath),
      durationMs: Value(durationMs),
      sizeBytes: Value(sizeBytes),
      documentUri: documentUri == null && nullToAbsent
          ? const Value.absent()
          : Value(documentUri),
      grantUri: grantUri == null && nullToAbsent
          ? const Value.absent()
          : Value(grantUri),
      displayName: displayName == null && nullToAbsent
          ? const Value.absent()
          : Value(displayName),
      modifiedAtMs: modifiedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(modifiedAtMs),
    );
  }

  factory BookPart.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BookPart(
      id: serializer.fromJson<String>(json['id']),
      bookId: serializer.fromJson<String>(json['bookId']),
      partIndex: serializer.fromJson<int>(json['partIndex']),
      relativePath: serializer.fromJson<String>(json['relativePath']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      documentUri: serializer.fromJson<String?>(json['documentUri']),
      grantUri: serializer.fromJson<String?>(json['grantUri']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      modifiedAtMs: serializer.fromJson<int?>(json['modifiedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bookId': serializer.toJson<String>(bookId),
      'partIndex': serializer.toJson<int>(partIndex),
      'relativePath': serializer.toJson<String>(relativePath),
      'durationMs': serializer.toJson<int>(durationMs),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'documentUri': serializer.toJson<String?>(documentUri),
      'grantUri': serializer.toJson<String?>(grantUri),
      'displayName': serializer.toJson<String?>(displayName),
      'modifiedAtMs': serializer.toJson<int?>(modifiedAtMs),
    };
  }

  BookPart copyWith({
    String? id,
    String? bookId,
    int? partIndex,
    String? relativePath,
    int? durationMs,
    int? sizeBytes,
    Value<String?> documentUri = const Value.absent(),
    Value<String?> grantUri = const Value.absent(),
    Value<String?> displayName = const Value.absent(),
    Value<int?> modifiedAtMs = const Value.absent(),
  }) => BookPart(
    id: id ?? this.id,
    bookId: bookId ?? this.bookId,
    partIndex: partIndex ?? this.partIndex,
    relativePath: relativePath ?? this.relativePath,
    durationMs: durationMs ?? this.durationMs,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    documentUri: documentUri.present ? documentUri.value : this.documentUri,
    grantUri: grantUri.present ? grantUri.value : this.grantUri,
    displayName: displayName.present ? displayName.value : this.displayName,
    modifiedAtMs: modifiedAtMs.present ? modifiedAtMs.value : this.modifiedAtMs,
  );
  BookPart copyWithCompanion(BookPartsCompanion data) {
    return BookPart(
      id: data.id.present ? data.id.value : this.id,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      partIndex: data.partIndex.present ? data.partIndex.value : this.partIndex,
      relativePath: data.relativePath.present
          ? data.relativePath.value
          : this.relativePath,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      documentUri: data.documentUri.present
          ? data.documentUri.value
          : this.documentUri,
      grantUri: data.grantUri.present ? data.grantUri.value : this.grantUri,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      modifiedAtMs: data.modifiedAtMs.present
          ? data.modifiedAtMs.value
          : this.modifiedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BookPart(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('partIndex: $partIndex, ')
          ..write('relativePath: $relativePath, ')
          ..write('durationMs: $durationMs, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('documentUri: $documentUri, ')
          ..write('grantUri: $grantUri, ')
          ..write('displayName: $displayName, ')
          ..write('modifiedAtMs: $modifiedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bookId,
    partIndex,
    relativePath,
    durationMs,
    sizeBytes,
    documentUri,
    grantUri,
    displayName,
    modifiedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BookPart &&
          other.id == this.id &&
          other.bookId == this.bookId &&
          other.partIndex == this.partIndex &&
          other.relativePath == this.relativePath &&
          other.durationMs == this.durationMs &&
          other.sizeBytes == this.sizeBytes &&
          other.documentUri == this.documentUri &&
          other.grantUri == this.grantUri &&
          other.displayName == this.displayName &&
          other.modifiedAtMs == this.modifiedAtMs);
}

class BookPartsCompanion extends UpdateCompanion<BookPart> {
  final Value<String> id;
  final Value<String> bookId;
  final Value<int> partIndex;
  final Value<String> relativePath;
  final Value<int> durationMs;
  final Value<int> sizeBytes;
  final Value<String?> documentUri;
  final Value<String?> grantUri;
  final Value<String?> displayName;
  final Value<int?> modifiedAtMs;
  final Value<int> rowid;
  const BookPartsCompanion({
    this.id = const Value.absent(),
    this.bookId = const Value.absent(),
    this.partIndex = const Value.absent(),
    this.relativePath = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.documentUri = const Value.absent(),
    this.grantUri = const Value.absent(),
    this.displayName = const Value.absent(),
    this.modifiedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BookPartsCompanion.insert({
    required String id,
    required String bookId,
    required int partIndex,
    required String relativePath,
    this.durationMs = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.documentUri = const Value.absent(),
    this.grantUri = const Value.absent(),
    this.displayName = const Value.absent(),
    this.modifiedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       bookId = Value(bookId),
       partIndex = Value(partIndex),
       relativePath = Value(relativePath);
  static Insertable<BookPart> custom({
    Expression<String>? id,
    Expression<String>? bookId,
    Expression<int>? partIndex,
    Expression<String>? relativePath,
    Expression<int>? durationMs,
    Expression<int>? sizeBytes,
    Expression<String>? documentUri,
    Expression<String>? grantUri,
    Expression<String>? displayName,
    Expression<int>? modifiedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bookId != null) 'book_id': bookId,
      if (partIndex != null) 'part_index': partIndex,
      if (relativePath != null) 'relative_path': relativePath,
      if (durationMs != null) 'duration_ms': durationMs,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (documentUri != null) 'document_uri': documentUri,
      if (grantUri != null) 'grant_uri': grantUri,
      if (displayName != null) 'display_name': displayName,
      if (modifiedAtMs != null) 'modified_at_ms': modifiedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BookPartsCompanion copyWith({
    Value<String>? id,
    Value<String>? bookId,
    Value<int>? partIndex,
    Value<String>? relativePath,
    Value<int>? durationMs,
    Value<int>? sizeBytes,
    Value<String?>? documentUri,
    Value<String?>? grantUri,
    Value<String?>? displayName,
    Value<int?>? modifiedAtMs,
    Value<int>? rowid,
  }) {
    return BookPartsCompanion(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      partIndex: partIndex ?? this.partIndex,
      relativePath: relativePath ?? this.relativePath,
      durationMs: durationMs ?? this.durationMs,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      documentUri: documentUri ?? this.documentUri,
      grantUri: grantUri ?? this.grantUri,
      displayName: displayName ?? this.displayName,
      modifiedAtMs: modifiedAtMs ?? this.modifiedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (partIndex.present) {
      map['part_index'] = Variable<int>(partIndex.value);
    }
    if (relativePath.present) {
      map['relative_path'] = Variable<String>(relativePath.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (documentUri.present) {
      map['document_uri'] = Variable<String>(documentUri.value);
    }
    if (grantUri.present) {
      map['grant_uri'] = Variable<String>(grantUri.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (modifiedAtMs.present) {
      map['modified_at_ms'] = Variable<int>(modifiedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookPartsCompanion(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('partIndex: $partIndex, ')
          ..write('relativePath: $relativePath, ')
          ..write('durationMs: $durationMs, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('documentUri: $documentUri, ')
          ..write('grantUri: $grantUri, ')
          ..write('displayName: $displayName, ')
          ..write('modifiedAtMs: $modifiedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LinkedGrantsTable extends LinkedGrants
    with TableInfo<$LinkedGrantsTable, LinkedGrant> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LinkedGrantsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _uriMeta = const VerificationMeta('uri');
  @override
  late final GeneratedColumn<String> uri = GeneratedColumn<String>(
    'uri',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"kind\" IN ('document', 'tree')"),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _takenAtMeta = const VerificationMeta(
    'takenAt',
  );
  @override
  late final GeneratedColumn<int> takenAt = GeneratedColumn<int>(
    'taken_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [uri, kind, takenAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'linked_grants';
  @override
  VerificationContext validateIntegrity(
    Insertable<LinkedGrant> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('uri')) {
      context.handle(
        _uriMeta,
        uri.isAcceptableOrUnknown(data['uri']!, _uriMeta),
      );
    } else if (isInserting) {
      context.missing(_uriMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('taken_at')) {
      context.handle(
        _takenAtMeta,
        takenAt.isAcceptableOrUnknown(data['taken_at']!, _takenAtMeta),
      );
    } else if (isInserting) {
      context.missing(_takenAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {uri};
  @override
  LinkedGrant map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LinkedGrant(
      uri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uri'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      takenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}taken_at'],
      )!,
    );
  }

  @override
  $LinkedGrantsTable createAlias(String alias) {
    return $LinkedGrantsTable(attachedDatabase, alias);
  }
}

class LinkedGrant extends DataClass implements Insertable<LinkedGrant> {
  /// The grant's URI.
  final String uri;

  /// `document` for a single picked file, `tree` for a picked folder.
  final String kind;

  /// When the grant was taken, epoch milliseconds.
  final int takenAt;
  const LinkedGrant({
    required this.uri,
    required this.kind,
    required this.takenAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['uri'] = Variable<String>(uri);
    map['kind'] = Variable<String>(kind);
    map['taken_at'] = Variable<int>(takenAt);
    return map;
  }

  LinkedGrantsCompanion toCompanion(bool nullToAbsent) {
    return LinkedGrantsCompanion(
      uri: Value(uri),
      kind: Value(kind),
      takenAt: Value(takenAt),
    );
  }

  factory LinkedGrant.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LinkedGrant(
      uri: serializer.fromJson<String>(json['uri']),
      kind: serializer.fromJson<String>(json['kind']),
      takenAt: serializer.fromJson<int>(json['takenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'uri': serializer.toJson<String>(uri),
      'kind': serializer.toJson<String>(kind),
      'takenAt': serializer.toJson<int>(takenAt),
    };
  }

  LinkedGrant copyWith({String? uri, String? kind, int? takenAt}) =>
      LinkedGrant(
        uri: uri ?? this.uri,
        kind: kind ?? this.kind,
        takenAt: takenAt ?? this.takenAt,
      );
  LinkedGrant copyWithCompanion(LinkedGrantsCompanion data) {
    return LinkedGrant(
      uri: data.uri.present ? data.uri.value : this.uri,
      kind: data.kind.present ? data.kind.value : this.kind,
      takenAt: data.takenAt.present ? data.takenAt.value : this.takenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LinkedGrant(')
          ..write('uri: $uri, ')
          ..write('kind: $kind, ')
          ..write('takenAt: $takenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(uri, kind, takenAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LinkedGrant &&
          other.uri == this.uri &&
          other.kind == this.kind &&
          other.takenAt == this.takenAt);
}

class LinkedGrantsCompanion extends UpdateCompanion<LinkedGrant> {
  final Value<String> uri;
  final Value<String> kind;
  final Value<int> takenAt;
  final Value<int> rowid;
  const LinkedGrantsCompanion({
    this.uri = const Value.absent(),
    this.kind = const Value.absent(),
    this.takenAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LinkedGrantsCompanion.insert({
    required String uri,
    required String kind,
    required int takenAt,
    this.rowid = const Value.absent(),
  }) : uri = Value(uri),
       kind = Value(kind),
       takenAt = Value(takenAt);
  static Insertable<LinkedGrant> custom({
    Expression<String>? uri,
    Expression<String>? kind,
    Expression<int>? takenAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (uri != null) 'uri': uri,
      if (kind != null) 'kind': kind,
      if (takenAt != null) 'taken_at': takenAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LinkedGrantsCompanion copyWith({
    Value<String>? uri,
    Value<String>? kind,
    Value<int>? takenAt,
    Value<int>? rowid,
  }) {
    return LinkedGrantsCompanion(
      uri: uri ?? this.uri,
      kind: kind ?? this.kind,
      takenAt: takenAt ?? this.takenAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (uri.present) {
      map['uri'] = Variable<String>(uri.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (takenAt.present) {
      map['taken_at'] = Variable<int>(takenAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LinkedGrantsCompanion(')
          ..write('uri: $uri, ')
          ..write('kind: $kind, ')
          ..write('takenAt: $takenAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChaptersTable extends Chapters with TableInfo<$ChaptersTable, Chapter> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChaptersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIndexMeta = const VerificationMeta(
    'chapterIndex',
  );
  @override
  late final GeneratedColumn<int> chapterIndex = GeneratedColumn<int>(
    'chapter_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bookId,
    chapterIndex,
    title,
    startMs,
    endMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chapters';
  @override
  VerificationContext validateIntegrity(
    Insertable<Chapter> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('chapter_index')) {
      context.handle(
        _chapterIndexMeta,
        chapterIndex.isAcceptableOrUnknown(
          data['chapter_index']!,
          _chapterIndexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_chapterIndexMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {bookId, chapterIndex},
  ];
  @override
  Chapter map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Chapter(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      chapterIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_index'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
    );
  }

  @override
  $ChaptersTable createAlias(String alias) {
    return $ChaptersTable(attachedDatabase, alias);
  }
}

class Chapter extends DataClass implements Insertable<Chapter> {
  /// UUID.
  final String id;

  /// Owning book.
  final String bookId;

  /// Zero-based order within the book.
  final int chapterIndex;

  /// Chapter title.
  final String title;

  /// Start offset in milliseconds from the start of the book.
  final int startMs;

  /// End offset in milliseconds from the start of the book.
  final int endMs;
  const Chapter({
    required this.id,
    required this.bookId,
    required this.chapterIndex,
    required this.title,
    required this.startMs,
    required this.endMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['book_id'] = Variable<String>(bookId);
    map['chapter_index'] = Variable<int>(chapterIndex);
    map['title'] = Variable<String>(title);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    return map;
  }

  ChaptersCompanion toCompanion(bool nullToAbsent) {
    return ChaptersCompanion(
      id: Value(id),
      bookId: Value(bookId),
      chapterIndex: Value(chapterIndex),
      title: Value(title),
      startMs: Value(startMs),
      endMs: Value(endMs),
    );
  }

  factory Chapter.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Chapter(
      id: serializer.fromJson<String>(json['id']),
      bookId: serializer.fromJson<String>(json['bookId']),
      chapterIndex: serializer.fromJson<int>(json['chapterIndex']),
      title: serializer.fromJson<String>(json['title']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bookId': serializer.toJson<String>(bookId),
      'chapterIndex': serializer.toJson<int>(chapterIndex),
      'title': serializer.toJson<String>(title),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
    };
  }

  Chapter copyWith({
    String? id,
    String? bookId,
    int? chapterIndex,
    String? title,
    int? startMs,
    int? endMs,
  }) => Chapter(
    id: id ?? this.id,
    bookId: bookId ?? this.bookId,
    chapterIndex: chapterIndex ?? this.chapterIndex,
    title: title ?? this.title,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
  );
  Chapter copyWithCompanion(ChaptersCompanion data) {
    return Chapter(
      id: data.id.present ? data.id.value : this.id,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      chapterIndex: data.chapterIndex.present
          ? data.chapterIndex.value
          : this.chapterIndex,
      title: data.title.present ? data.title.value : this.title,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Chapter(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, bookId, chapterIndex, title, startMs, endMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Chapter &&
          other.id == this.id &&
          other.bookId == this.bookId &&
          other.chapterIndex == this.chapterIndex &&
          other.title == this.title &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs);
}

class ChaptersCompanion extends UpdateCompanion<Chapter> {
  final Value<String> id;
  final Value<String> bookId;
  final Value<int> chapterIndex;
  final Value<String> title;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<int> rowid;
  const ChaptersCompanion({
    this.id = const Value.absent(),
    this.bookId = const Value.absent(),
    this.chapterIndex = const Value.absent(),
    this.title = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChaptersCompanion.insert({
    required String id,
    required String bookId,
    required int chapterIndex,
    required String title,
    required int startMs,
    required int endMs,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       bookId = Value(bookId),
       chapterIndex = Value(chapterIndex),
       title = Value(title),
       startMs = Value(startMs),
       endMs = Value(endMs);
  static Insertable<Chapter> custom({
    Expression<String>? id,
    Expression<String>? bookId,
    Expression<int>? chapterIndex,
    Expression<String>? title,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bookId != null) 'book_id': bookId,
      if (chapterIndex != null) 'chapter_index': chapterIndex,
      if (title != null) 'title': title,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChaptersCompanion copyWith({
    Value<String>? id,
    Value<String>? bookId,
    Value<int>? chapterIndex,
    Value<String>? title,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<int>? rowid,
  }) {
    return ChaptersCompanion(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      title: title ?? this.title,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (chapterIndex.present) {
      map['chapter_index'] = Variable<int>(chapterIndex.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChaptersCompanion(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProgressTable extends Progress
    with TableInfo<$ProgressTable, ProgressData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProgressTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _finishedMeta = const VerificationMeta(
    'finished',
  );
  @override
  late final GeneratedColumn<bool> finished = GeneratedColumn<bool>(
    'finished',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("finished" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _positionBeforeFinishMsMeta =
      const VerificationMeta('positionBeforeFinishMs');
  @override
  late final GeneratedColumn<int> positionBeforeFinishMs = GeneratedColumn<int>(
    'position_before_finish_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPauseAtMeta = const VerificationMeta(
    'lastPauseAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPauseAt = GeneratedColumn<DateTime>(
    'last_pause_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _speedMeta = const VerificationMeta('speed');
  @override
  late final GeneratedColumn<double> speed = GeneratedColumn<double>(
    'speed',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPlayedAtMeta = const VerificationMeta(
    'lastPlayedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPlayedAt = GeneratedColumn<DateTime>(
    'last_played_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    positionMs,
    finished,
    positionBeforeFinishMs,
    lastPauseAt,
    speed,
    lastPlayedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'progress';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProgressData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    }
    if (data.containsKey('finished')) {
      context.handle(
        _finishedMeta,
        finished.isAcceptableOrUnknown(data['finished']!, _finishedMeta),
      );
    }
    if (data.containsKey('position_before_finish_ms')) {
      context.handle(
        _positionBeforeFinishMsMeta,
        positionBeforeFinishMs.isAcceptableOrUnknown(
          data['position_before_finish_ms']!,
          _positionBeforeFinishMsMeta,
        ),
      );
    }
    if (data.containsKey('last_pause_at')) {
      context.handle(
        _lastPauseAtMeta,
        lastPauseAt.isAcceptableOrUnknown(
          data['last_pause_at']!,
          _lastPauseAtMeta,
        ),
      );
    }
    if (data.containsKey('speed')) {
      context.handle(
        _speedMeta,
        speed.isAcceptableOrUnknown(data['speed']!, _speedMeta),
      );
    }
    if (data.containsKey('last_played_at')) {
      context.handle(
        _lastPlayedAtMeta,
        lastPlayedAt.isAcceptableOrUnknown(
          data['last_played_at']!,
          _lastPlayedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  ProgressData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProgressData(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      finished: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}finished'],
      )!,
      positionBeforeFinishMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_before_finish_ms'],
      ),
      lastPauseAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_pause_at'],
      ),
      speed: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}speed'],
      ),
      lastPlayedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_played_at'],
      ),
    );
  }

  @override
  $ProgressTable createAlias(String alias) {
    return $ProgressTable(attachedDatabase, alias);
  }
}

class ProgressData extends DataClass implements Insertable<ProgressData> {
  /// The book this row belongs to.
  final String bookId;

  /// Position in milliseconds from the start of the book.
  final int positionMs;

  /// Whether the book is marked finished.
  final bool finished;

  /// Position kept when a book was marked finished, so it can be undone.
  final int? positionBeforeFinishMs;

  /// When playback last paused (used by smart rewind).
  final DateTime? lastPauseAt;

  /// Per-book playback speed; null means use the global speed.
  final double? speed;

  /// When the book was last played; null if never.
  final DateTime? lastPlayedAt;
  const ProgressData({
    required this.bookId,
    required this.positionMs,
    required this.finished,
    this.positionBeforeFinishMs,
    this.lastPauseAt,
    this.speed,
    this.lastPlayedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['position_ms'] = Variable<int>(positionMs);
    map['finished'] = Variable<bool>(finished);
    if (!nullToAbsent || positionBeforeFinishMs != null) {
      map['position_before_finish_ms'] = Variable<int>(positionBeforeFinishMs);
    }
    if (!nullToAbsent || lastPauseAt != null) {
      map['last_pause_at'] = Variable<DateTime>(lastPauseAt);
    }
    if (!nullToAbsent || speed != null) {
      map['speed'] = Variable<double>(speed);
    }
    if (!nullToAbsent || lastPlayedAt != null) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt);
    }
    return map;
  }

  ProgressCompanion toCompanion(bool nullToAbsent) {
    return ProgressCompanion(
      bookId: Value(bookId),
      positionMs: Value(positionMs),
      finished: Value(finished),
      positionBeforeFinishMs: positionBeforeFinishMs == null && nullToAbsent
          ? const Value.absent()
          : Value(positionBeforeFinishMs),
      lastPauseAt: lastPauseAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPauseAt),
      speed: speed == null && nullToAbsent
          ? const Value.absent()
          : Value(speed),
      lastPlayedAt: lastPlayedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPlayedAt),
    );
  }

  factory ProgressData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProgressData(
      bookId: serializer.fromJson<String>(json['bookId']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      finished: serializer.fromJson<bool>(json['finished']),
      positionBeforeFinishMs: serializer.fromJson<int?>(
        json['positionBeforeFinishMs'],
      ),
      lastPauseAt: serializer.fromJson<DateTime?>(json['lastPauseAt']),
      speed: serializer.fromJson<double?>(json['speed']),
      lastPlayedAt: serializer.fromJson<DateTime?>(json['lastPlayedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'positionMs': serializer.toJson<int>(positionMs),
      'finished': serializer.toJson<bool>(finished),
      'positionBeforeFinishMs': serializer.toJson<int?>(positionBeforeFinishMs),
      'lastPauseAt': serializer.toJson<DateTime?>(lastPauseAt),
      'speed': serializer.toJson<double?>(speed),
      'lastPlayedAt': serializer.toJson<DateTime?>(lastPlayedAt),
    };
  }

  ProgressData copyWith({
    String? bookId,
    int? positionMs,
    bool? finished,
    Value<int?> positionBeforeFinishMs = const Value.absent(),
    Value<DateTime?> lastPauseAt = const Value.absent(),
    Value<double?> speed = const Value.absent(),
    Value<DateTime?> lastPlayedAt = const Value.absent(),
  }) => ProgressData(
    bookId: bookId ?? this.bookId,
    positionMs: positionMs ?? this.positionMs,
    finished: finished ?? this.finished,
    positionBeforeFinishMs: positionBeforeFinishMs.present
        ? positionBeforeFinishMs.value
        : this.positionBeforeFinishMs,
    lastPauseAt: lastPauseAt.present ? lastPauseAt.value : this.lastPauseAt,
    speed: speed.present ? speed.value : this.speed,
    lastPlayedAt: lastPlayedAt.present ? lastPlayedAt.value : this.lastPlayedAt,
  );
  ProgressData copyWithCompanion(ProgressCompanion data) {
    return ProgressData(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      finished: data.finished.present ? data.finished.value : this.finished,
      positionBeforeFinishMs: data.positionBeforeFinishMs.present
          ? data.positionBeforeFinishMs.value
          : this.positionBeforeFinishMs,
      lastPauseAt: data.lastPauseAt.present
          ? data.lastPauseAt.value
          : this.lastPauseAt,
      speed: data.speed.present ? data.speed.value : this.speed,
      lastPlayedAt: data.lastPlayedAt.present
          ? data.lastPlayedAt.value
          : this.lastPlayedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProgressData(')
          ..write('bookId: $bookId, ')
          ..write('positionMs: $positionMs, ')
          ..write('finished: $finished, ')
          ..write('positionBeforeFinishMs: $positionBeforeFinishMs, ')
          ..write('lastPauseAt: $lastPauseAt, ')
          ..write('speed: $speed, ')
          ..write('lastPlayedAt: $lastPlayedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    positionMs,
    finished,
    positionBeforeFinishMs,
    lastPauseAt,
    speed,
    lastPlayedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProgressData &&
          other.bookId == this.bookId &&
          other.positionMs == this.positionMs &&
          other.finished == this.finished &&
          other.positionBeforeFinishMs == this.positionBeforeFinishMs &&
          other.lastPauseAt == this.lastPauseAt &&
          other.speed == this.speed &&
          other.lastPlayedAt == this.lastPlayedAt);
}

class ProgressCompanion extends UpdateCompanion<ProgressData> {
  final Value<String> bookId;
  final Value<int> positionMs;
  final Value<bool> finished;
  final Value<int?> positionBeforeFinishMs;
  final Value<DateTime?> lastPauseAt;
  final Value<double?> speed;
  final Value<DateTime?> lastPlayedAt;
  final Value<int> rowid;
  const ProgressCompanion({
    this.bookId = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.finished = const Value.absent(),
    this.positionBeforeFinishMs = const Value.absent(),
    this.lastPauseAt = const Value.absent(),
    this.speed = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProgressCompanion.insert({
    required String bookId,
    this.positionMs = const Value.absent(),
    this.finished = const Value.absent(),
    this.positionBeforeFinishMs = const Value.absent(),
    this.lastPauseAt = const Value.absent(),
    this.speed = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId);
  static Insertable<ProgressData> custom({
    Expression<String>? bookId,
    Expression<int>? positionMs,
    Expression<bool>? finished,
    Expression<int>? positionBeforeFinishMs,
    Expression<DateTime>? lastPauseAt,
    Expression<double>? speed,
    Expression<DateTime>? lastPlayedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (positionMs != null) 'position_ms': positionMs,
      if (finished != null) 'finished': finished,
      if (positionBeforeFinishMs != null)
        'position_before_finish_ms': positionBeforeFinishMs,
      if (lastPauseAt != null) 'last_pause_at': lastPauseAt,
      if (speed != null) 'speed': speed,
      if (lastPlayedAt != null) 'last_played_at': lastPlayedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProgressCompanion copyWith({
    Value<String>? bookId,
    Value<int>? positionMs,
    Value<bool>? finished,
    Value<int?>? positionBeforeFinishMs,
    Value<DateTime?>? lastPauseAt,
    Value<double?>? speed,
    Value<DateTime?>? lastPlayedAt,
    Value<int>? rowid,
  }) {
    return ProgressCompanion(
      bookId: bookId ?? this.bookId,
      positionMs: positionMs ?? this.positionMs,
      finished: finished ?? this.finished,
      positionBeforeFinishMs:
          positionBeforeFinishMs ?? this.positionBeforeFinishMs,
      lastPauseAt: lastPauseAt ?? this.lastPauseAt,
      speed: speed ?? this.speed,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (finished.present) {
      map['finished'] = Variable<bool>(finished.value);
    }
    if (positionBeforeFinishMs.present) {
      map['position_before_finish_ms'] = Variable<int>(
        positionBeforeFinishMs.value,
      );
    }
    if (lastPauseAt.present) {
      map['last_pause_at'] = Variable<DateTime>(lastPauseAt.value);
    }
    if (speed.present) {
      map['speed'] = Variable<double>(speed.value);
    }
    if (lastPlayedAt.present) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProgressCompanion(')
          ..write('bookId: $bookId, ')
          ..write('positionMs: $positionMs, ')
          ..write('finished: $finished, ')
          ..write('positionBeforeFinishMs: $positionBeforeFinishMs, ')
          ..write('lastPauseAt: $lastPauseAt, ')
          ..write('speed: $speed, ')
          ..write('lastPlayedAt: $lastPlayedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SettingsTable extends Settings with TableInfo<$SettingsTable, Setting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<Setting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Setting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Setting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SettingsTable createAlias(String alias) {
    return $SettingsTable(attachedDatabase, alias);
  }
}

class Setting extends DataClass implements Insertable<Setting> {
  /// Setting key.
  final String key;

  /// Setting value, usually JSON.
  final String value;
  const Setting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SettingsCompanion toCompanion(bool nullToAbsent) {
    return SettingsCompanion(key: Value(key), value: Value(value));
  }

  factory Setting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Setting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  Setting copyWith({String? key, String? value}) =>
      Setting(key: key ?? this.key, value: value ?? this.value);
  Setting copyWithCompanion(SettingsCompanion data) {
    return Setting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Setting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Setting && other.key == this.key && other.value == this.value);
}

class SettingsCompanion extends UpdateCompanion<Setting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<Setting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AcquisitionAttemptsTable extends AcquisitionAttempts
    with TableInfo<$AcquisitionAttemptsTable, AcquisitionAttemptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AcquisitionAttemptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginNameMeta = const VerificationMeta(
    'pluginName',
  );
  @override
  late final GeneratedColumn<String> pluginName = GeneratedColumn<String>(
    'plugin_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _methodMeta = const VerificationMeta('method');
  @override
  late final GeneratedColumn<String> method = GeneratedColumn<String>(
    'method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _creditCostMeta = const VerificationMeta(
    'creditCost',
  );
  @override
  late final GeneratedColumn<int> creditCost = GeneratedColumn<int>(
    'credit_cost',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confirmationKindMeta = const VerificationMeta(
    'confirmationKind',
  );
  @override
  late final GeneratedColumn<String> confirmationKind = GeneratedColumn<String>(
    'confirmation_kind',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"confirmation_kind\" = 'sheet'"),
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('sheet'),
  );
  @override
  late final GeneratedColumnWithTypeConverter<AcquisitionOutcome, String>
  outcome =
      GeneratedColumn<String>(
        'outcome',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<AcquisitionOutcome>(
        $AcquisitionAttemptsTable.$converteroutcome,
      );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<int> startedAt = GeneratedColumn<int>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedAtMeta = const VerificationMeta(
    'finishedAt',
  );
  @override
  late final GeneratedColumn<int> finishedAt = GeneratedColumn<int>(
    'finished_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _libraryBookIdMeta = const VerificationMeta(
    'libraryBookId',
  );
  @override
  late final GeneratedColumn<String> libraryBookId = GeneratedColumn<String>(
    'library_book_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    pluginId,
    pluginName,
    sourceId,
    title,
    method,
    creditCost,
    confirmationKind,
    outcome,
    errorCode,
    errorMessage,
    startedAt,
    finishedAt,
    libraryBookId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'acquisition_attempts';
  @override
  VerificationContext validateIntegrity(
    Insertable<AcquisitionAttemptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('plugin_name')) {
      context.handle(
        _pluginNameMeta,
        pluginName.isAcceptableOrUnknown(data['plugin_name']!, _pluginNameMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginNameMeta);
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('method')) {
      context.handle(
        _methodMeta,
        method.isAcceptableOrUnknown(data['method']!, _methodMeta),
      );
    } else if (isInserting) {
      context.missing(_methodMeta);
    }
    if (data.containsKey('credit_cost')) {
      context.handle(
        _creditCostMeta,
        creditCost.isAcceptableOrUnknown(data['credit_cost']!, _creditCostMeta),
      );
    } else if (isInserting) {
      context.missing(_creditCostMeta);
    }
    if (data.containsKey('confirmation_kind')) {
      context.handle(
        _confirmationKindMeta,
        confirmationKind.isAcceptableOrUnknown(
          data['confirmation_kind']!,
          _confirmationKindMeta,
        ),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('finished_at')) {
      context.handle(
        _finishedAtMeta,
        finishedAt.isAcceptableOrUnknown(data['finished_at']!, _finishedAtMeta),
      );
    }
    if (data.containsKey('library_book_id')) {
      context.handle(
        _libraryBookIdMeta,
        libraryBookId.isAcceptableOrUnknown(
          data['library_book_id']!,
          _libraryBookIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AcquisitionAttemptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AcquisitionAttemptRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      pluginName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_name'],
      )!,
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      method: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}method'],
      )!,
      creditCost: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}credit_cost'],
      )!,
      confirmationKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}confirmation_kind'],
      )!,
      outcome: $AcquisitionAttemptsTable.$converteroutcome.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}outcome'],
        )!,
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}started_at'],
      )!,
      finishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}finished_at'],
      ),
      libraryBookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}library_book_id'],
      ),
    );
  }

  @override
  $AcquisitionAttemptsTable createAlias(String alias) {
    return $AcquisitionAttemptsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<AcquisitionOutcome, String, String>
  $converteroutcome = const EnumNameConverter<AcquisitionOutcome>(
    AcquisitionOutcome.values,
  );
}

class AcquisitionAttemptRow extends DataClass
    implements Insertable<AcquisitionAttemptRow> {
  /// Attempt id (generated by the audit store).
  final String id;

  /// The plugin's id. Plain text: not a reference.
  final String pluginId;

  /// The plugin's display name when the attempt started, so the history
  /// reads well after the plugin is removed.
  final String pluginName;

  /// The book's id at the source.
  final String sourceId;

  /// The book's title when the attempt started.
  final String title;

  /// Acquisition method (`credit`).
  final String method;

  /// Cost shown in the confirmation, in credits.
  final int creditCost;

  /// How the user confirmed; always `sheet`.
  final String confirmationKind;

  /// How the attempt ended.
  final AcquisitionOutcome outcome;

  /// Error code of a failed or uncertain attempt.
  final String? errorCode;

  /// Short sanitised message of a failed or uncertain attempt.
  final String? errorMessage;

  /// When the attempt started, epoch milliseconds (UTC).
  final int startedAt;

  /// When the outcome was recorded, epoch milliseconds; null while pending.
  final int? finishedAt;

  /// The library book a completed attempt created. Plain text: the record
  /// outlives the book.
  final String? libraryBookId;
  const AcquisitionAttemptRow({
    required this.id,
    required this.pluginId,
    required this.pluginName,
    required this.sourceId,
    required this.title,
    required this.method,
    required this.creditCost,
    required this.confirmationKind,
    required this.outcome,
    this.errorCode,
    this.errorMessage,
    required this.startedAt,
    this.finishedAt,
    this.libraryBookId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['plugin_id'] = Variable<String>(pluginId);
    map['plugin_name'] = Variable<String>(pluginName);
    map['source_id'] = Variable<String>(sourceId);
    map['title'] = Variable<String>(title);
    map['method'] = Variable<String>(method);
    map['credit_cost'] = Variable<int>(creditCost);
    map['confirmation_kind'] = Variable<String>(confirmationKind);
    {
      map['outcome'] = Variable<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toSql(outcome),
      );
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['started_at'] = Variable<int>(startedAt);
    if (!nullToAbsent || finishedAt != null) {
      map['finished_at'] = Variable<int>(finishedAt);
    }
    if (!nullToAbsent || libraryBookId != null) {
      map['library_book_id'] = Variable<String>(libraryBookId);
    }
    return map;
  }

  AcquisitionAttemptsCompanion toCompanion(bool nullToAbsent) {
    return AcquisitionAttemptsCompanion(
      id: Value(id),
      pluginId: Value(pluginId),
      pluginName: Value(pluginName),
      sourceId: Value(sourceId),
      title: Value(title),
      method: Value(method),
      creditCost: Value(creditCost),
      confirmationKind: Value(confirmationKind),
      outcome: Value(outcome),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      startedAt: Value(startedAt),
      finishedAt: finishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(finishedAt),
      libraryBookId: libraryBookId == null && nullToAbsent
          ? const Value.absent()
          : Value(libraryBookId),
    );
  }

  factory AcquisitionAttemptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AcquisitionAttemptRow(
      id: serializer.fromJson<String>(json['id']),
      pluginId: serializer.fromJson<String>(json['pluginId']),
      pluginName: serializer.fromJson<String>(json['pluginName']),
      sourceId: serializer.fromJson<String>(json['sourceId']),
      title: serializer.fromJson<String>(json['title']),
      method: serializer.fromJson<String>(json['method']),
      creditCost: serializer.fromJson<int>(json['creditCost']),
      confirmationKind: serializer.fromJson<String>(json['confirmationKind']),
      outcome: $AcquisitionAttemptsTable.$converteroutcome.fromJson(
        serializer.fromJson<String>(json['outcome']),
      ),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      startedAt: serializer.fromJson<int>(json['startedAt']),
      finishedAt: serializer.fromJson<int?>(json['finishedAt']),
      libraryBookId: serializer.fromJson<String?>(json['libraryBookId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'pluginId': serializer.toJson<String>(pluginId),
      'pluginName': serializer.toJson<String>(pluginName),
      'sourceId': serializer.toJson<String>(sourceId),
      'title': serializer.toJson<String>(title),
      'method': serializer.toJson<String>(method),
      'creditCost': serializer.toJson<int>(creditCost),
      'confirmationKind': serializer.toJson<String>(confirmationKind),
      'outcome': serializer.toJson<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toJson(outcome),
      ),
      'errorCode': serializer.toJson<String?>(errorCode),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'startedAt': serializer.toJson<int>(startedAt),
      'finishedAt': serializer.toJson<int?>(finishedAt),
      'libraryBookId': serializer.toJson<String?>(libraryBookId),
    };
  }

  AcquisitionAttemptRow copyWith({
    String? id,
    String? pluginId,
    String? pluginName,
    String? sourceId,
    String? title,
    String? method,
    int? creditCost,
    String? confirmationKind,
    AcquisitionOutcome? outcome,
    Value<String?> errorCode = const Value.absent(),
    Value<String?> errorMessage = const Value.absent(),
    int? startedAt,
    Value<int?> finishedAt = const Value.absent(),
    Value<String?> libraryBookId = const Value.absent(),
  }) => AcquisitionAttemptRow(
    id: id ?? this.id,
    pluginId: pluginId ?? this.pluginId,
    pluginName: pluginName ?? this.pluginName,
    sourceId: sourceId ?? this.sourceId,
    title: title ?? this.title,
    method: method ?? this.method,
    creditCost: creditCost ?? this.creditCost,
    confirmationKind: confirmationKind ?? this.confirmationKind,
    outcome: outcome ?? this.outcome,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt.present ? finishedAt.value : this.finishedAt,
    libraryBookId: libraryBookId.present
        ? libraryBookId.value
        : this.libraryBookId,
  );
  AcquisitionAttemptRow copyWithCompanion(AcquisitionAttemptsCompanion data) {
    return AcquisitionAttemptRow(
      id: data.id.present ? data.id.value : this.id,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      pluginName: data.pluginName.present
          ? data.pluginName.value
          : this.pluginName,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      title: data.title.present ? data.title.value : this.title,
      method: data.method.present ? data.method.value : this.method,
      creditCost: data.creditCost.present
          ? data.creditCost.value
          : this.creditCost,
      confirmationKind: data.confirmationKind.present
          ? data.confirmationKind.value
          : this.confirmationKind,
      outcome: data.outcome.present ? data.outcome.value : this.outcome,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      finishedAt: data.finishedAt.present
          ? data.finishedAt.value
          : this.finishedAt,
      libraryBookId: data.libraryBookId.present
          ? data.libraryBookId.value
          : this.libraryBookId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AcquisitionAttemptRow(')
          ..write('id: $id, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginName: $pluginName, ')
          ..write('sourceId: $sourceId, ')
          ..write('title: $title, ')
          ..write('method: $method, ')
          ..write('creditCost: $creditCost, ')
          ..write('confirmationKind: $confirmationKind, ')
          ..write('outcome: $outcome, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('libraryBookId: $libraryBookId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    pluginId,
    pluginName,
    sourceId,
    title,
    method,
    creditCost,
    confirmationKind,
    outcome,
    errorCode,
    errorMessage,
    startedAt,
    finishedAt,
    libraryBookId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcquisitionAttemptRow &&
          other.id == this.id &&
          other.pluginId == this.pluginId &&
          other.pluginName == this.pluginName &&
          other.sourceId == this.sourceId &&
          other.title == this.title &&
          other.method == this.method &&
          other.creditCost == this.creditCost &&
          other.confirmationKind == this.confirmationKind &&
          other.outcome == this.outcome &&
          other.errorCode == this.errorCode &&
          other.errorMessage == this.errorMessage &&
          other.startedAt == this.startedAt &&
          other.finishedAt == this.finishedAt &&
          other.libraryBookId == this.libraryBookId);
}

class AcquisitionAttemptsCompanion
    extends UpdateCompanion<AcquisitionAttemptRow> {
  final Value<String> id;
  final Value<String> pluginId;
  final Value<String> pluginName;
  final Value<String> sourceId;
  final Value<String> title;
  final Value<String> method;
  final Value<int> creditCost;
  final Value<String> confirmationKind;
  final Value<AcquisitionOutcome> outcome;
  final Value<String?> errorCode;
  final Value<String?> errorMessage;
  final Value<int> startedAt;
  final Value<int?> finishedAt;
  final Value<String?> libraryBookId;
  final Value<int> rowid;
  const AcquisitionAttemptsCompanion({
    this.id = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.pluginName = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.title = const Value.absent(),
    this.method = const Value.absent(),
    this.creditCost = const Value.absent(),
    this.confirmationKind = const Value.absent(),
    this.outcome = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.finishedAt = const Value.absent(),
    this.libraryBookId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AcquisitionAttemptsCompanion.insert({
    required String id,
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required String method,
    required int creditCost,
    this.confirmationKind = const Value.absent(),
    required AcquisitionOutcome outcome,
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    required int startedAt,
    this.finishedAt = const Value.absent(),
    this.libraryBookId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       pluginId = Value(pluginId),
       pluginName = Value(pluginName),
       sourceId = Value(sourceId),
       title = Value(title),
       method = Value(method),
       creditCost = Value(creditCost),
       outcome = Value(outcome),
       startedAt = Value(startedAt);
  static Insertable<AcquisitionAttemptRow> custom({
    Expression<String>? id,
    Expression<String>? pluginId,
    Expression<String>? pluginName,
    Expression<String>? sourceId,
    Expression<String>? title,
    Expression<String>? method,
    Expression<int>? creditCost,
    Expression<String>? confirmationKind,
    Expression<String>? outcome,
    Expression<String>? errorCode,
    Expression<String>? errorMessage,
    Expression<int>? startedAt,
    Expression<int>? finishedAt,
    Expression<String>? libraryBookId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (pluginId != null) 'plugin_id': pluginId,
      if (pluginName != null) 'plugin_name': pluginName,
      if (sourceId != null) 'source_id': sourceId,
      if (title != null) 'title': title,
      if (method != null) 'method': method,
      if (creditCost != null) 'credit_cost': creditCost,
      if (confirmationKind != null) 'confirmation_kind': confirmationKind,
      if (outcome != null) 'outcome': outcome,
      if (errorCode != null) 'error_code': errorCode,
      if (errorMessage != null) 'error_message': errorMessage,
      if (startedAt != null) 'started_at': startedAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      if (libraryBookId != null) 'library_book_id': libraryBookId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AcquisitionAttemptsCompanion copyWith({
    Value<String>? id,
    Value<String>? pluginId,
    Value<String>? pluginName,
    Value<String>? sourceId,
    Value<String>? title,
    Value<String>? method,
    Value<int>? creditCost,
    Value<String>? confirmationKind,
    Value<AcquisitionOutcome>? outcome,
    Value<String?>? errorCode,
    Value<String?>? errorMessage,
    Value<int>? startedAt,
    Value<int?>? finishedAt,
    Value<String?>? libraryBookId,
    Value<int>? rowid,
  }) {
    return AcquisitionAttemptsCompanion(
      id: id ?? this.id,
      pluginId: pluginId ?? this.pluginId,
      pluginName: pluginName ?? this.pluginName,
      sourceId: sourceId ?? this.sourceId,
      title: title ?? this.title,
      method: method ?? this.method,
      creditCost: creditCost ?? this.creditCost,
      confirmationKind: confirmationKind ?? this.confirmationKind,
      outcome: outcome ?? this.outcome,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      libraryBookId: libraryBookId ?? this.libraryBookId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (pluginName.present) {
      map['plugin_name'] = Variable<String>(pluginName.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (method.present) {
      map['method'] = Variable<String>(method.value);
    }
    if (creditCost.present) {
      map['credit_cost'] = Variable<int>(creditCost.value);
    }
    if (confirmationKind.present) {
      map['confirmation_kind'] = Variable<String>(confirmationKind.value);
    }
    if (outcome.present) {
      map['outcome'] = Variable<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toSql(outcome.value),
      );
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<int>(startedAt.value);
    }
    if (finishedAt.present) {
      map['finished_at'] = Variable<int>(finishedAt.value);
    }
    if (libraryBookId.present) {
      map['library_book_id'] = Variable<String>(libraryBookId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AcquisitionAttemptsCompanion(')
          ..write('id: $id, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginName: $pluginName, ')
          ..write('sourceId: $sourceId, ')
          ..write('title: $title, ')
          ..write('method: $method, ')
          ..write('creditCost: $creditCost, ')
          ..write('confirmationKind: $confirmationKind, ')
          ..write('outcome: $outcome, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('libraryBookId: $libraryBookId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$LibraryDatabase extends GeneratedDatabase {
  _$LibraryDatabase(QueryExecutor e) : super(e);
  $LibraryDatabaseManager get managers => $LibraryDatabaseManager(this);
  late final $ItemsTable items = $ItemsTable(this);
  late final $BookPartsTable bookParts = $BookPartsTable(this);
  late final $LinkedGrantsTable linkedGrants = $LinkedGrantsTable(this);
  late final $ChaptersTable chapters = $ChaptersTable(this);
  late final $ProgressTable progress = $ProgressTable(this);
  late final $SettingsTable settings = $SettingsTable(this);
  late final $AcquisitionAttemptsTable acquisitionAttempts =
      $AcquisitionAttemptsTable(this);
  late final Index itemsParentOrder = Index(
    'items_parent_order',
    'CREATE INDEX items_parent_order ON items (parent_id, sort_order)',
  );
  late final Index itemsTitleNormalized = Index(
    'items_title_normalized',
    'CREATE INDEX items_title_normalized ON items (title_normalized)',
  );
  late final Index itemsContentHash = Index(
    'items_content_hash',
    'CREATE INDEX items_content_hash ON items (content_hash)',
  );
  late final Index itemsAddedAt = Index(
    'items_added_at',
    'CREATE INDEX items_added_at ON items (added_at)',
  );
  late final Index bookPartsBookOrder = Index(
    'book_parts_book_order',
    'CREATE INDEX book_parts_book_order ON book_parts (book_id, part_index)',
  );
  late final Index chaptersBookOrder = Index(
    'chapters_book_order',
    'CREATE INDEX chapters_book_order ON chapters (book_id, chapter_index)',
  );
  late final Index progressLastPlayed = Index(
    'progress_last_played',
    'CREATE INDEX progress_last_played ON progress (last_played_at)',
  );
  late final Index acquisitionAttemptsStarted = Index(
    'acquisition_attempts_started',
    'CREATE INDEX acquisition_attempts_started ON acquisition_attempts (started_at)',
  );
  late final Index acquisitionAttemptsPluginStarted = Index(
    'acquisition_attempts_plugin_started',
    'CREATE INDEX acquisition_attempts_plugin_started ON acquisition_attempts (plugin_id, started_at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    items,
    bookParts,
    linkedGrants,
    chapters,
    progress,
    settings,
    acquisitionAttempts,
    itemsParentOrder,
    itemsTitleNormalized,
    itemsContentHash,
    itemsAddedAt,
    bookPartsBookOrder,
    chaptersBookOrder,
    progressLastPlayed,
    acquisitionAttemptsStarted,
    acquisitionAttemptsPluginStarted,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('items', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('book_parts', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chapters', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('progress', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ItemsTableCreateCompanionBuilder = ItemsCompanion Function({
  required String id,
  required ItemKind kind,
  Value<String?> parentId,
  Value<int> sortOrder,
  required String title,
  Value<String> titleNormalized,
  Value<String?> author,
  Value<String?> coverPath,
  Value<String?> sourceId,
  Value<String?> sourceUrl,
  Value<String?> contentHash,
  required DateTime addedAt,
  Value<String> authorNormalized,
  Value<int> rowid,
});
typedef $$ItemsTableUpdateCompanionBuilder = ItemsCompanion Function({
  Value<String> id,
  Value<ItemKind> kind,
  Value<String?> parentId,
  Value<int> sortOrder,
  Value<String> title,
  Value<String> titleNormalized,
  Value<String?> author,
  Value<String?> coverPath,
  Value<String?> sourceId,
  Value<String?> sourceUrl,
  Value<String?> contentHash,
  Value<DateTime> addedAt,
  Value<String> authorNormalized,
  Value<int> rowid,
});

final class $$ItemsTableReferences
    extends BaseReferences<_$LibraryDatabase, $ItemsTable, Item> {
  $$ItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _parentIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('items__parent_id__items__id');

  $$ItemsTableProcessedTableManager? get parentId {
    final $_column = $_itemColumn<String>('parent_id');
    if ($_column == null) return null;
    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_parentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$BookPartsTable, List<BookPart>>
  _bookPartsRefsTable(_$LibraryDatabase db) => MultiTypedResultKey.fromTable(
    db.bookParts,
    aliasName: 'items__id__book_parts__book_id',
  );

  $$BookPartsTableProcessedTableManager get bookPartsRefs {
    final manager = $$BookPartsTableTableManager(
      $_db,
      $_db.bookParts,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_bookPartsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ChaptersTable, List<Chapter>> _chaptersRefsTable(
    _$LibraryDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.chapters,
    aliasName: 'items__id__chapters__book_id',
  );

  $$ChaptersTableProcessedTableManager get chaptersRefs {
    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_chaptersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ProgressTable, List<ProgressData>>
  _progressRefsTable(_$LibraryDatabase db) => MultiTypedResultKey.fromTable(
    db.progress,
    aliasName: 'items__id__progress__book_id',
  );

  $$ProgressTableProcessedTableManager get progressRefs {
    final manager = $$ProgressTableTableManager(
      $_db,
      $_db.progress,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_progressRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ItemsTableFilterComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ItemKind, ItemKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get parentId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> bookPartsRefs(
    Expression<bool> Function($$BookPartsTableFilterComposer f) f,
  ) {
    final $$BookPartsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableFilterComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> chaptersRefs(
    Expression<bool> Function($$ChaptersTableFilterComposer f) f,
  ) {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> progressRefs(
    Expression<bool> Function($$ProgressTableFilterComposer f) f,
  ) {
    final $$ProgressTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.progress,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProgressTableFilterComposer(
            $db: $db,
            $table: $db.progress,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ItemsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get parentId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ItemsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ItemKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => column,
  );

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumn<String> get coverPath =>
      $composableBuilder(column: $table.coverPath, builder: (column) => column);

  GeneratedColumn<String> get sourceId =>
      $composableBuilder(column: $table.sourceId, builder: (column) => column);

  GeneratedColumn<String> get sourceUrl =>
      $composableBuilder(column: $table.sourceUrl, builder: (column) => column);

  GeneratedColumn<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get parentId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> bookPartsRefs<T extends Object>(
    Expression<T> Function($$BookPartsTableAnnotationComposer a) f,
  ) {
    final $$BookPartsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableAnnotationComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> chaptersRefs<T extends Object>(
    Expression<T> Function($$ChaptersTableAnnotationComposer a) f,
  ) {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> progressRefs<T extends Object>(
    Expression<T> Function($$ProgressTableAnnotationComposer a) f,
  ) {
    final $$ProgressTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.progress,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProgressTableAnnotationComposer(
            $db: $db,
            $table: $db.progress,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ItemsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ItemsTable,
          Item,
          $$ItemsTableFilterComposer,
          $$ItemsTableOrderingComposer,
          $$ItemsTableAnnotationComposer,
          $$ItemsTableCreateCompanionBuilder,
          $$ItemsTableUpdateCompanionBuilder,
          (Item, $$ItemsTableReferences),
          Item,
          PrefetchHooks Function({
            bool parentId,
            bool bookPartsRefs,
            bool chaptersRefs,
            bool progressRefs,
          })
        > {
  $$ItemsTableTableManager(_$LibraryDatabase db, $ItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<ItemKind> kind = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> titleNormalized = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceId = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
                Value<String?> contentHash = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<String> authorNormalized = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion(
                id: id,
                kind: kind,
                parentId: parentId,
                sortOrder: sortOrder,
                title: title,
                titleNormalized: titleNormalized,
                author: author,
                coverPath: coverPath,
                sourceId: sourceId,
                sourceUrl: sourceUrl,
                contentHash: contentHash,
                addedAt: addedAt,
                authorNormalized: authorNormalized,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required ItemKind kind,
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                required String title,
                Value<String> titleNormalized = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceId = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
                Value<String?> contentHash = const Value.absent(),
                required DateTime addedAt,
                Value<String> authorNormalized = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion.insert(
                id: id,
                kind: kind,
                parentId: parentId,
                sortOrder: sortOrder,
                title: title,
                titleNormalized: titleNormalized,
                author: author,
                coverPath: coverPath,
                sourceId: sourceId,
                sourceUrl: sourceUrl,
                contentHash: contentHash,
                addedAt: addedAt,
                authorNormalized: authorNormalized,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ItemsTable, Item>(table),
                  $$ItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                parentId = false,
                bookPartsRefs = false,
                chaptersRefs = false,
                progressRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (bookPartsRefs) db.bookParts,
                    if (chaptersRefs) db.chapters,
                    if (progressRefs) db.progress,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (parentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.parentId,
                            referencedTable: $$ItemsTableReferences
                                ._parentIdTable(db),
                            referencedColumn: $$ItemsTableReferences
                                ._parentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (bookPartsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          BookPart,
                          $BookPartsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._bookPartsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).bookPartsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (chaptersRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          Chapter,
                          $ChaptersTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._chaptersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).chaptersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (progressRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          ProgressData,
                          $ProgressTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._progressRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).progressRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ItemsTable,
      Item,
      $$ItemsTableFilterComposer,
      $$ItemsTableOrderingComposer,
      $$ItemsTableAnnotationComposer,
      $$ItemsTableCreateCompanionBuilder,
      $$ItemsTableUpdateCompanionBuilder,
      (Item, $$ItemsTableReferences),
      Item,
      PrefetchHooks Function({
        bool parentId,
        bool bookPartsRefs,
        bool chaptersRefs,
        bool progressRefs,
      })
    >;
typedef $$BookPartsTableCreateCompanionBuilder = BookPartsCompanion Function({
  required String id,
  required String bookId,
  required int partIndex,
  required String relativePath,
  Value<int> durationMs,
  Value<int> sizeBytes,
  Value<String?> documentUri,
  Value<String?> grantUri,
  Value<String?> displayName,
  Value<int?> modifiedAtMs,
  Value<int> rowid,
});
typedef $$BookPartsTableUpdateCompanionBuilder = BookPartsCompanion Function({
  Value<String> id,
  Value<String> bookId,
  Value<int> partIndex,
  Value<String> relativePath,
  Value<int> durationMs,
  Value<int> sizeBytes,
  Value<String?> documentUri,
  Value<String?> grantUri,
  Value<String?> displayName,
  Value<int?> modifiedAtMs,
  Value<int> rowid,
});

final class $$BookPartsTableReferences
    extends BaseReferences<_$LibraryDatabase, $BookPartsTable, BookPart> {
  $$BookPartsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('book_parts__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$BookPartsTableFilterComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get partIndex => $composableBuilder(
    column: $table.partIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get grantUri => $composableBuilder(
    column: $table.grantUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookPartsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get partIndex => $composableBuilder(
    column: $table.partIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get grantUri => $composableBuilder(
    column: $table.grantUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookPartsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get partIndex =>
      $composableBuilder(column: $table.partIndex, builder: (column) => column);

  GeneratedColumn<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => column,
  );

  GeneratedColumn<String> get grantUri =>
      $composableBuilder(column: $table.grantUri, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookPartsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $BookPartsTable,
          BookPart,
          $$BookPartsTableFilterComposer,
          $$BookPartsTableOrderingComposer,
          $$BookPartsTableAnnotationComposer,
          $$BookPartsTableCreateCompanionBuilder,
          $$BookPartsTableUpdateCompanionBuilder,
          (BookPart, $$BookPartsTableReferences),
          BookPart,
          PrefetchHooks Function({bool bookId})
        > {
  $$BookPartsTableTableManager(_$LibraryDatabase db, $BookPartsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BookPartsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BookPartsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BookPartsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<int> partIndex = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> documentUri = const Value.absent(),
                Value<String?> grantUri = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> modifiedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookPartsCompanion(
                id: id,
                bookId: bookId,
                partIndex: partIndex,
                relativePath: relativePath,
                durationMs: durationMs,
                sizeBytes: sizeBytes,
                documentUri: documentUri,
                grantUri: grantUri,
                displayName: displayName,
                modifiedAtMs: modifiedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String bookId,
                required int partIndex,
                required String relativePath,
                Value<int> durationMs = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> documentUri = const Value.absent(),
                Value<String?> grantUri = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> modifiedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookPartsCompanion.insert(
                id: id,
                bookId: bookId,
                partIndex: partIndex,
                relativePath: relativePath,
                durationMs: durationMs,
                sizeBytes: sizeBytes,
                documentUri: documentUri,
                grantUri: grantUri,
                displayName: displayName,
                modifiedAtMs: modifiedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BookPartsTable, BookPart>(table),
                  $$BookPartsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$BookPartsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$BookPartsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$BookPartsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $BookPartsTable,
      BookPart,
      $$BookPartsTableFilterComposer,
      $$BookPartsTableOrderingComposer,
      $$BookPartsTableAnnotationComposer,
      $$BookPartsTableCreateCompanionBuilder,
      $$BookPartsTableUpdateCompanionBuilder,
      (BookPart, $$BookPartsTableReferences),
      BookPart,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$LinkedGrantsTableCreateCompanionBuilder =
    LinkedGrantsCompanion Function({
      required String uri,
      required String kind,
      required int takenAt,
      Value<int> rowid,
    });
typedef $$LinkedGrantsTableUpdateCompanionBuilder =
    LinkedGrantsCompanion Function({
      Value<String> uri,
      Value<String> kind,
      Value<int> takenAt,
      Value<int> rowid,
    });

class $$LinkedGrantsTableFilterComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get uri => $composableBuilder(
    column: $table.uri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get takenAt => $composableBuilder(
    column: $table.takenAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LinkedGrantsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get uri => $composableBuilder(
    column: $table.uri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get takenAt => $composableBuilder(
    column: $table.takenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LinkedGrantsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get uri =>
      $composableBuilder(column: $table.uri, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get takenAt =>
      $composableBuilder(column: $table.takenAt, builder: (column) => column);
}

class $$LinkedGrantsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $LinkedGrantsTable,
          LinkedGrant,
          $$LinkedGrantsTableFilterComposer,
          $$LinkedGrantsTableOrderingComposer,
          $$LinkedGrantsTableAnnotationComposer,
          $$LinkedGrantsTableCreateCompanionBuilder,
          $$LinkedGrantsTableUpdateCompanionBuilder,
          (
            LinkedGrant,
            BaseReferences<_$LibraryDatabase, $LinkedGrantsTable, LinkedGrant>,
          ),
          LinkedGrant,
          PrefetchHooks Function()
        > {
  $$LinkedGrantsTableTableManager(
    _$LibraryDatabase db,
    $LinkedGrantsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LinkedGrantsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LinkedGrantsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LinkedGrantsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> uri = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<int> takenAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LinkedGrantsCompanion(
                uri: uri,
                kind: kind,
                takenAt: takenAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String uri,
                required String kind,
                required int takenAt,
                Value<int> rowid = const Value.absent(),
              }) => LinkedGrantsCompanion.insert(
                uri: uri,
                kind: kind,
                takenAt: takenAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LinkedGrantsTable, LinkedGrant>(table),
                  BaseReferences<
                    _$LibraryDatabase,
                    $LinkedGrantsTable,
                    LinkedGrant
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LinkedGrantsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $LinkedGrantsTable,
      LinkedGrant,
      $$LinkedGrantsTableFilterComposer,
      $$LinkedGrantsTableOrderingComposer,
      $$LinkedGrantsTableAnnotationComposer,
      $$LinkedGrantsTableCreateCompanionBuilder,
      $$LinkedGrantsTableUpdateCompanionBuilder,
      (
        LinkedGrant,
        BaseReferences<_$LibraryDatabase, $LinkedGrantsTable, LinkedGrant>,
      ),
      LinkedGrant,
      PrefetchHooks Function()
    >;
typedef $$ChaptersTableCreateCompanionBuilder = ChaptersCompanion Function({
  required String id,
  required String bookId,
  required int chapterIndex,
  required String title,
  required int startMs,
  required int endMs,
  Value<int> rowid,
});
typedef $$ChaptersTableUpdateCompanionBuilder = ChaptersCompanion Function({
  Value<String> id,
  Value<String> bookId,
  Value<int> chapterIndex,
  Value<String> title,
  Value<int> startMs,
  Value<int> endMs,
  Value<int> rowid,
});

final class $$ChaptersTableReferences
    extends BaseReferences<_$LibraryDatabase, $ChaptersTable, Chapter> {
  $$ChaptersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('chapters__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ChaptersTableFilterComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ChaptersTable,
          Chapter,
          $$ChaptersTableFilterComposer,
          $$ChaptersTableOrderingComposer,
          $$ChaptersTableAnnotationComposer,
          $$ChaptersTableCreateCompanionBuilder,
          $$ChaptersTableUpdateCompanionBuilder,
          (Chapter, $$ChaptersTableReferences),
          Chapter,
          PrefetchHooks Function({bool bookId})
        > {
  $$ChaptersTableTableManager(_$LibraryDatabase db, $ChaptersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChaptersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChaptersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChaptersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<int> chapterIndex = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChaptersCompanion(
                id: id,
                bookId: bookId,
                chapterIndex: chapterIndex,
                title: title,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String bookId,
                required int chapterIndex,
                required String title,
                required int startMs,
                required int endMs,
                Value<int> rowid = const Value.absent(),
              }) => ChaptersCompanion.insert(
                id: id,
                bookId: bookId,
                chapterIndex: chapterIndex,
                title: title,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChaptersTable, Chapter>(table),
                  $$ChaptersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$ChaptersTableReferences._bookIdTable(
                          db,
                        ),
                        referencedColumn: $$ChaptersTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ChaptersTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ChaptersTable,
      Chapter,
      $$ChaptersTableFilterComposer,
      $$ChaptersTableOrderingComposer,
      $$ChaptersTableAnnotationComposer,
      $$ChaptersTableCreateCompanionBuilder,
      $$ChaptersTableUpdateCompanionBuilder,
      (Chapter, $$ChaptersTableReferences),
      Chapter,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$ProgressTableCreateCompanionBuilder = ProgressCompanion Function({
  required String bookId,
  Value<int> positionMs,
  Value<bool> finished,
  Value<int?> positionBeforeFinishMs,
  Value<DateTime?> lastPauseAt,
  Value<double?> speed,
  Value<DateTime?> lastPlayedAt,
  Value<int> rowid,
});
typedef $$ProgressTableUpdateCompanionBuilder = ProgressCompanion Function({
  Value<String> bookId,
  Value<int> positionMs,
  Value<bool> finished,
  Value<int?> positionBeforeFinishMs,
  Value<DateTime?> lastPauseAt,
  Value<double?> speed,
  Value<DateTime?> lastPlayedAt,
  Value<int> rowid,
});

final class $$ProgressTableReferences
    extends BaseReferences<_$LibraryDatabase, $ProgressTable, ProgressData> {
  $$ProgressTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('progress__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ProgressTableFilterComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get finished =>
      $composableBuilder(column: $table.finished, builder: (column) => column);

  GeneratedColumn<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => column,
  );

  GeneratedColumn<double> get speed =>
      $composableBuilder(column: $table.speed, builder: (column) => column);

  GeneratedColumn<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ProgressTable,
          ProgressData,
          $$ProgressTableFilterComposer,
          $$ProgressTableOrderingComposer,
          $$ProgressTableAnnotationComposer,
          $$ProgressTableCreateCompanionBuilder,
          $$ProgressTableUpdateCompanionBuilder,
          (ProgressData, $$ProgressTableReferences),
          ProgressData,
          PrefetchHooks Function({bool bookId})
        > {
  $$ProgressTableTableManager(_$LibraryDatabase db, $ProgressTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProgressTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProgressTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProgressTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<int?> positionBeforeFinishMs = const Value.absent(),
                Value<DateTime?> lastPauseAt = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProgressCompanion(
                bookId: bookId,
                positionMs: positionMs,
                finished: finished,
                positionBeforeFinishMs: positionBeforeFinishMs,
                lastPauseAt: lastPauseAt,
                speed: speed,
                lastPlayedAt: lastPlayedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                Value<int> positionMs = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<int?> positionBeforeFinishMs = const Value.absent(),
                Value<DateTime?> lastPauseAt = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProgressCompanion.insert(
                bookId: bookId,
                positionMs: positionMs,
                finished: finished,
                positionBeforeFinishMs: positionBeforeFinishMs,
                lastPauseAt: lastPauseAt,
                speed: speed,
                lastPlayedAt: lastPlayedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProgressTable, ProgressData>(table),
                  $$ProgressTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$ProgressTableReferences._bookIdTable(
                          db,
                        ),
                        referencedColumn: $$ProgressTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ProgressTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ProgressTable,
      ProgressData,
      $$ProgressTableFilterComposer,
      $$ProgressTableOrderingComposer,
      $$ProgressTableAnnotationComposer,
      $$ProgressTableCreateCompanionBuilder,
      $$ProgressTableUpdateCompanionBuilder,
      (ProgressData, $$ProgressTableReferences),
      ProgressData,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$SettingsTableCreateCompanionBuilder = SettingsCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$SettingsTableUpdateCompanionBuilder = SettingsCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$SettingsTableFilterComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SettingsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SettingsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SettingsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $SettingsTable,
          Setting,
          $$SettingsTableFilterComposer,
          $$SettingsTableOrderingComposer,
          $$SettingsTableAnnotationComposer,
          $$SettingsTableCreateCompanionBuilder,
          $$SettingsTableUpdateCompanionBuilder,
          (Setting, BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>),
          Setting,
          PrefetchHooks Function()
        > {
  $$SettingsTableTableManager(_$LibraryDatabase db, $SettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SettingsTable, Setting>(table),
                  BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $SettingsTable,
      Setting,
      $$SettingsTableFilterComposer,
      $$SettingsTableOrderingComposer,
      $$SettingsTableAnnotationComposer,
      $$SettingsTableCreateCompanionBuilder,
      $$SettingsTableUpdateCompanionBuilder,
      (Setting, BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>),
      Setting,
      PrefetchHooks Function()
    >;
typedef $$AcquisitionAttemptsTableCreateCompanionBuilder =
    AcquisitionAttemptsCompanion Function({
      required String id,
      required String pluginId,
      required String pluginName,
      required String sourceId,
      required String title,
      required String method,
      required int creditCost,
      Value<String> confirmationKind,
      required AcquisitionOutcome outcome,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      required int startedAt,
      Value<int?> finishedAt,
      Value<String?> libraryBookId,
      Value<int> rowid,
    });
typedef $$AcquisitionAttemptsTableUpdateCompanionBuilder =
    AcquisitionAttemptsCompanion Function({
      Value<String> id,
      Value<String> pluginId,
      Value<String> pluginName,
      Value<String> sourceId,
      Value<String> title,
      Value<String> method,
      Value<int> creditCost,
      Value<String> confirmationKind,
      Value<AcquisitionOutcome> outcome,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> startedAt,
      Value<int?> finishedAt,
      Value<String?> libraryBookId,
      Value<int> rowid,
    });

class $$AcquisitionAttemptsTableFilterComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<AcquisitionOutcome, AcquisitionOutcome, String>
  get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AcquisitionAttemptsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AcquisitionAttemptsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceId =>
      $composableBuilder(column: $table.sourceId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get method =>
      $composableBuilder(column: $table.method, builder: (column) => column);

  GeneratedColumn<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => column,
  );

  GeneratedColumn<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<AcquisitionOutcome, String> get outcome =>
      $composableBuilder(column: $table.outcome, builder: (column) => column);

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => column,
  );
}

class $$AcquisitionAttemptsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $AcquisitionAttemptsTable,
          AcquisitionAttemptRow,
          $$AcquisitionAttemptsTableFilterComposer,
          $$AcquisitionAttemptsTableOrderingComposer,
          $$AcquisitionAttemptsTableAnnotationComposer,
          $$AcquisitionAttemptsTableCreateCompanionBuilder,
          $$AcquisitionAttemptsTableUpdateCompanionBuilder,
          (
            AcquisitionAttemptRow,
            BaseReferences<
              _$LibraryDatabase,
              $AcquisitionAttemptsTable,
              AcquisitionAttemptRow
            >,
          ),
          AcquisitionAttemptRow,
          PrefetchHooks Function()
        > {
  $$AcquisitionAttemptsTableTableManager(
    _$LibraryDatabase db,
    $AcquisitionAttemptsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AcquisitionAttemptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AcquisitionAttemptsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AcquisitionAttemptsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> pluginId = const Value.absent(),
                Value<String> pluginName = const Value.absent(),
                Value<String> sourceId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> method = const Value.absent(),
                Value<int> creditCost = const Value.absent(),
                Value<String> confirmationKind = const Value.absent(),
                Value<AcquisitionOutcome> outcome = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> startedAt = const Value.absent(),
                Value<int?> finishedAt = const Value.absent(),
                Value<String?> libraryBookId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AcquisitionAttemptsCompanion(
                id: id,
                pluginId: pluginId,
                pluginName: pluginName,
                sourceId: sourceId,
                title: title,
                method: method,
                creditCost: creditCost,
                confirmationKind: confirmationKind,
                outcome: outcome,
                errorCode: errorCode,
                errorMessage: errorMessage,
                startedAt: startedAt,
                finishedAt: finishedAt,
                libraryBookId: libraryBookId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String pluginId,
                required String pluginName,
                required String sourceId,
                required String title,
                required String method,
                required int creditCost,
                Value<String> confirmationKind = const Value.absent(),
                required AcquisitionOutcome outcome,
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                required int startedAt,
                Value<int?> finishedAt = const Value.absent(),
                Value<String?> libraryBookId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AcquisitionAttemptsCompanion.insert(
                id: id,
                pluginId: pluginId,
                pluginName: pluginName,
                sourceId: sourceId,
                title: title,
                method: method,
                creditCost: creditCost,
                confirmationKind: confirmationKind,
                outcome: outcome,
                errorCode: errorCode,
                errorMessage: errorMessage,
                startedAt: startedAt,
                finishedAt: finishedAt,
                libraryBookId: libraryBookId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AcquisitionAttemptsTable, AcquisitionAttemptRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LibraryDatabase,
                    $AcquisitionAttemptsTable,
                    AcquisitionAttemptRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AcquisitionAttemptsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $AcquisitionAttemptsTable,
      AcquisitionAttemptRow,
      $$AcquisitionAttemptsTableFilterComposer,
      $$AcquisitionAttemptsTableOrderingComposer,
      $$AcquisitionAttemptsTableAnnotationComposer,
      $$AcquisitionAttemptsTableCreateCompanionBuilder,
      $$AcquisitionAttemptsTableUpdateCompanionBuilder,
      (
        AcquisitionAttemptRow,
        BaseReferences<
          _$LibraryDatabase,
          $AcquisitionAttemptsTable,
          AcquisitionAttemptRow
        >,
      ),
      AcquisitionAttemptRow,
      PrefetchHooks Function()
    >;

class $LibraryDatabaseManager {
  final _$LibraryDatabase _db;
  $LibraryDatabaseManager(this._db);
  $$ItemsTableTableManager get items =>
      $$ItemsTableTableManager(_db, _db.items);
  $$BookPartsTableTableManager get bookParts =>
      $$BookPartsTableTableManager(_db, _db.bookParts);
  $$LinkedGrantsTableTableManager get linkedGrants =>
      $$LinkedGrantsTableTableManager(_db, _db.linkedGrants);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db, _db.chapters);
  $$ProgressTableTableManager get progress =>
      $$ProgressTableTableManager(_db, _db.progress);
  $$SettingsTableTableManager get settings =>
      $$SettingsTableTableManager(_db, _db.settings);
  $$AcquisitionAttemptsTableTableManager get acquisitionAttempts =>
      $$AcquisitionAttemptsTableTableManager(_db, _db.acquisitionAttempts);
}
