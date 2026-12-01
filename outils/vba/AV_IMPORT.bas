Attribute VB_Name = "AV_IMPORT"
Option Explicit
'==============================================================================
'  IMPORT DES ERREURS AVEREES  -  MODULE AUTONOME
'  Suivi Pick & Pack  -  Rexel CLR Champigneulles 5406
'
'  Ce module ne depend d'aucun autre module du classeur : il porte sa propre
'  normalisation, sa propre lecture de registre, ses propres dates et son
'  propre rapport. Aucune continuation de ligne. Tous les noms commencent
'  par AV_ ou m : aucun conflit possible avec l'existant.
'
'  FILTRES, tous obligatoires
'     colonne A   Mode de resolution    -> CLR QTE, CLR REF, ou cellule vide
'     colonne P   CL PREPA              -> 5406
'     colonne R   Mode de preparation   -> DETA ou CART
'     colonne Q   Date preparation      -> date imputee a l'erreur
'
'  IMPUTATION
'     colonne T   Ope_controle          -> s'il est renseigne, c'est lui
'     colonne S   Operateur de prepa    -> sinon seulement
'
'  Les colonnes sont retrouvees par leur libelle ; les lettres ci-dessus ne
'  servent que de repli si l'entete change.
'
'  ARCHIVE
'     colonne B   N de litige           -> inscrit dans ARCHIVE_LITIGES.
'     Un numero archive n'est plus jamais compte : ni au meme operateur,
'     ni a un autre, ni apres suppression d'une ligne, ni depuis un autre
'     fichier. Seuls les litiges reellement imputes y entrent : un litige
'     refuse faute de matricule connu reste importable.
'
'  17/09/2026 : AVEREES et ARCHIVE_LITIGES sont rendus entierement visibles
'  avant ecriture et tri, et leurs dernieres lignes sont reperees par lecture
'  complete (AV_DerLigne). End(xlUp) s'arretait a la derniere ligne VISIBLE
'  d'un onglet filtre : un nouveau lot pouvait ecraser des litiges masques.
'  Les copies AV_IMPORT1 et Module1 ont ete videes (nom de macro ambigu).
'
'  A LANCER :  AV_ImporterAverees
'==============================================================================

Private Const AV_SITE As String = "5406"

Private mLues As Long
Private mPerim As Long
Private mNouv As Long
Private mDeja As Long
Private mRefus As Long
Private mDateKO As Long
Private mAvert As String
Private mDicoMat As Object
Private mDicoLit As Object
Private mInconnus As Object
Private mLot As Collection


Public Sub AV_ImporterAverees()
    Dim fichiers As Variant
    Dim i As Long
    Dim wsAv As Worksheet
    Dim wsArc As Worksheet
    Dim msg As String
    Dim k As Variant
    Dim nbFic As Long
    Dim calcAvant As XlCalculation

    On Error GoTo KO

    fichiers = Application.GetOpenFilename("Extractions litiges (*.xls*),*.xls*", 1, "Choisir une ou plusieurs extractions de litiges", , True)
    If VarType(fichiers) = vbBoolean Then Exit Sub

    mLues = 0
    mPerim = 0
    mNouv = 0
    mDeja = 0
    mRefus = 0
    mDateKO = 0
    mAvert = ""

    Set wsAv = AV_FeuilleAverees()
    Set wsArc = AV_FeuilleArchive()
    Set mDicoMat = AV_Registre()
    Set mDicoLit = AV_Archive(wsArc, wsAv)
    Set mInconnus = CreateObject("Scripting.Dictionary")
    Set mLot = New Collection

    If mDicoMat.Count = 0 Then
        MsgBox "Aucun matricule lisible en OPERATEURS A7:A70. Import annule.", vbCritical, "Suivi Pick & Pack"
        Exit Sub
    End If

    calcAvant = Application.Calculation
    Application.Calculation = xlCalculationManual
    Application.ScreenUpdating = False
    Application.DisplayAlerts = False

    For i = LBound(fichiers) To UBound(fichiers)
        AV_LireFichier CStr(fichiers(i))
        nbFic = nbFic + 1
    Next i

    If mLot.Count > 0 Then
        AV_EcrireAverees wsAv, mLot
        AV_EcrireArchive wsArc, mLot
    End If

    AV_BrancherColonneM
    AV_BrancherBouton

    Application.DisplayAlerts = True
    Application.Calculation = calcAvant
    Application.ScreenUpdating = True
    Application.Calculate

    msg = "Fichiers traites                : " & nbFic & vbCrLf
    msg = msg & "Lignes lues                     : " & Format$(mLues, "#,##0") & vbCrLf
    msg = msg & "Lignes dans le perimetre        : " & mPerim & vbCrLf
    msg = msg & String(46, "-") & vbCrLf
    msg = msg & "ERREURS AVEREES ENREGISTREES    : " & mNouv & vbCrLf
    msg = msg & String(46, "-") & vbCrLf
    msg = msg & "Deja comptees (litige archive)  : " & mDeja & vbCrLf
    msg = msg & "Refusees, matricule inconnu     : " & mRefus & vbCrLf
    If mDateKO > 0 Then msg = msg & "Refusees, date illisible        : " & mDateKO & vbCrLf

    If mInconnus.Count > 0 Then
        msg = msg & vbCrLf & "MATRICULES INCONNUS (" & mInconnus.Count & ") - aucune erreur imputee :" & vbCrLf
        For Each k In mInconnus.Keys
            msg = msg & "   - matricule " & k & "   (" & mInconnus(k) & " litige(s))" & vbCrLf
        Next k
        msg = msg & vbCrLf & "Ajouter ces personnes dans OPERATEURS puis relancer le meme fichier :" & vbCrLf
        msg = msg & "les litiges deja enregistres ne seront pas dupliques." & vbCrLf
    Else
        msg = msg & vbCrLf & "Tous les matricules rencontres sont au registre." & vbCrLf
    End If

    If Len(mAvert) > 0 Then msg = msg & vbCrLf & "A VERIFIER :" & vbCrLf & mAvert
    msg = msg & vbCrLf & "Archive : " & mDicoLit.Count & " numeros de litige deja comptes." & vbCrLf

    AV_Rapport msg
    MsgBox msg, vbInformation, "Suivi Pick & Pack"
    Exit Sub

KO:
    Application.DisplayAlerts = True
    Application.Calculation = xlCalculationAutomatic
    Application.ScreenUpdating = True
    MsgBox "Import interrompu, rien n'a ete enregistre." & vbCrLf & vbCrLf & "Erreur " & Err.Number & " : " & Err.Description, vbCritical, "Suivi Pick & Pack"
End Sub


'------------------------------------------------------------------------------
Private Sub AV_LireFichier(ByVal chemin As String)
    Dim wbS As Workbook
    Dim ws As Worksheet
    Dim ligEnt As Long
    Dim derL As Long
    Dim derC As Long
    Dim r As Long
    Dim colRes As Long
    Dim colLit As Long
    Dim colSite As Long
    Dim colJour As Long
    Dim colMode As Long
    Dim colOpe As Long
    Dim colCtrl As Long
    Dim colMotif As Long
    Dim colAgence As Long
    Dim colClient As Long
    Dim colRefC As Long
    Dim colRefR As Long
    Dim colQteC As Long
    Dim colQteL As Long
    Dim donnees As Variant
    Dim vRes As String
    Dim vMode As String
    Dim matS As String
    Dim matT As String
    Dim matFin As String
    Dim nomOp As String
    Dim jour As Date
    Dim lit As String

    Set wbS = Workbooks.Open(chemin, ReadOnly:=True, UpdateLinks:=0)
    Set ws = AV_FeuilleLitiges(wbS, ligEnt)

    If ws Is Nothing Then
        mAvert = mAvert & "   - " & AV_NomCourt(chemin) & " : aucune feuille de litiges reconnue, fichier ignore." & vbCrLf
        wbS.Close False
        Exit Sub
    End If

    derC = ws.Cells(ligEnt, ws.Columns.Count).End(xlToLeft).Column
    If derC < 20 Then derC = 30

    colRes = AV_Col(ws, ligEnt, derC, "MODE DE RESOLUTION", 1)
    colLit = AV_Col(ws, ligEnt, derC, "N DE LITIGE", 2)
    colSite = AV_Col(ws, ligEnt, derC, "CL PREPA", 16)
    colJour = AV_Col(ws, ligEnt, derC, "DATE PREPARATION", 17)
    colMode = AV_Col(ws, ligEnt, derC, "MODE DE PREPARATION", 18)
    colOpe = AV_Col(ws, ligEnt, derC, "OPERATEUR DE PREPARATION", 19)
    colCtrl = AV_Col(ws, ligEnt, derC, "OPE CONTROLE", 20)
    colMotif = AV_Col(ws, ligEnt, derC, "MOTIF DU LITIGE", 5)
    colAgence = AV_Col(ws, ligEnt, derC, "LIBELLE AGENCE", 9)
    colClient = AV_Col(ws, ligEnt, derC, "NOM CLIENT", 15)
    colRefC = AV_Col(ws, ligEnt, derC, "REFERENCE REXEL COMMANDEE", 24)
    colRefR = AV_Col(ws, ligEnt, derC, "REFERENCE REXEL RECUE", 29)
    colQteC = AV_Col(ws, ligEnt, derC, "QUANTITE COMMANDEE", 26)
    colQteL = AV_Col(ws, ligEnt, derC, "QUANTITE EN LITIGE", 27)

    If colRes = 0 Or colSite = 0 Or colJour = 0 Or colMode = 0 Or colOpe = 0 Then
        mAvert = mAvert & "   - " & AV_NomCourt(chemin) & " : colonnes de filtre introuvables, fichier ignore." & vbCrLf
        wbS.Close False
        Exit Sub
    End If

    derL = AV_DerLigne(ws, colLit & "," & colSite & "," & colJour & "," & colOpe, 1)
    If derL <= ligEnt Then
        wbS.Close False
        Exit Sub
    End If

    donnees = ws.Range(ws.Cells(ligEnt + 1, 1), ws.Cells(derL, derC)).Value

    For r = 1 To UBound(donnees, 1)
        lit = AV_Texte(AV_Cel(donnees, r, colLit))
        If lit <> "" Then mLues = mLues + 1

        vRes = UCase$(AV_Texte(AV_Cel(donnees, r, colRes)))
        If vRes = "" Then vRes = "(VIDE)"

        If vRes = "CLR QTE" Or vRes = "CLR REF" Or vRes = "(VIDE)" Then
            If AV_Matricule(AV_Cel(donnees, r, colSite)) = AV_SITE Then
                vMode = UCase$(AV_Texte(AV_Cel(donnees, r, colMode)))
                If vMode = "DETA" Or vMode = "CART" Then

                    mPerim = mPerim + 1
                    jour = AV_Date(AV_Cel(donnees, r, colJour))
                    matS = AV_Matricule(AV_Cel(donnees, r, colOpe))
                    matT = AV_Matricule(AV_Cel(donnees, r, colCtrl))
                    If matT <> "" Then
                        matFin = matT
                    Else
                        matFin = matS
                    End If

                    If jour = 0 Then
                        mDateKO = mDateKO + 1
                        mAvert = mAvert & "   - litige " & lit & " : date illisible, ligne refusee." & vbCrLf
                    ElseIf lit <> "" And mDicoLit.Exists(lit) Then
                        mDeja = mDeja + 1
                    ElseIf matFin = "" Then
                        mRefus = mRefus + 1
                        AV_Compter mInconnus, "(aucun)"
                    ElseIf Not mDicoMat.Exists(matFin) Then
                        mRefus = mRefus + 1
                        AV_Compter mInconnus, matFin
                    Else
                        nomOp = mDicoMat(matFin)
                        mNouv = mNouv + 1
                        If lit <> "" Then mDicoLit.Add lit, 1
                        mLot.Add Array(jour, nomOp, lit, vRes, vMode, AV_Cel(donnees, r, colMotif), AV_Cel(donnees, r, colAgence), AV_Cel(donnees, r, colClient), AV_Cel(donnees, r, colRefC), AV_Cel(donnees, r, colRefR), AV_Cel(donnees, r, colQteC), AV_Cel(donnees, r, colQteL), matS, matT, AV_NomCourt(chemin) & " / " & ws.Name)
                    End If

                End If
            End If
        End If
    Next r

    wbS.Close False
End Sub


'------------------------------------------------------------------------------
Private Function AV_FeuilleLitiges(wbS As Workbook, ByRef ligEnt As Long) As Worksheet
    Dim ws As Worksheet
    Dim r As Long
    Dim c As Long
    Dim lab As String
    Dim n As Long

    For Each ws In wbS.Worksheets
        If ws.Visible = xlSheetVisible Then
            For r = 1 To 10
                n = 0
                For c = 1 To 30
                    lab = AV_Norm(ws.Cells(r, c).Value)
                    If lab = "MODE DE RESOLUTION" Then n = n + 1
                    If lab = "CL PREPA" Then n = n + 1
                    If lab = "MODE DE PREPARATION" Then n = n + 1
                Next c
                If n >= 2 Then
                    ligEnt = r
                    Set AV_FeuilleLitiges = ws
                    Exit Function
                End If
            Next r
        End If
    Next ws
End Function


Private Function AV_Col(ws As Worksheet, ByVal ligEnt As Long, ByVal derC As Long, ByVal libelle As String, ByVal repli As Long) As Long
    Dim c As Long
    For c = 1 To derC
        If AV_Norm(ws.Cells(ligEnt, c).Value) = libelle Then
            AV_Col = c
            Exit Function
        End If
    Next c
    If repli <= derC Then AV_Col = repli
End Function


Private Function AV_Cel(donnees As Variant, ByVal r As Long, ByVal c As Long) As Variant
    If c <= 0 Then Exit Function
    If c > UBound(donnees, 2) Then Exit Function
    If IsError(donnees(r, c)) Then Exit Function
    AV_Cel = donnees(r, c)
End Function


Private Sub AV_Compter(dic As Object, ByVal cle As String)
    If dic.Exists(cle) Then
        dic(cle) = dic(cle) + 1
    Else
        dic.Add cle, 1
    End If
End Sub


'------------------------------------------------------------------------------
'  Texte, normalisation, matricule, date : sans parametres regionaux.
'------------------------------------------------------------------------------
Private Function AV_Texte(ByVal v As Variant) As String
    On Error Resume Next
    If IsError(v) Then Exit Function
    If IsEmpty(v) Then Exit Function
    If IsNull(v) Then Exit Function
    AV_Texte = Trim$(CStr(v))
End Function


Private Function AV_Norm(ByVal v As Variant) As String
    Dim s As String
    Dim i As Long
    Dim ch As String
    Dim cod As Long
    Dim res As String

    s = UCase$(AV_Texte(v))
    For i = 1 To Len(s)
        ch = Mid$(s, i, 1)
        cod = AscW(ch)
        Select Case cod
            Case 192 To 197, 224 To 229
                ch = "A"
            Case 199, 231
                ch = "C"
            Case 200 To 203, 232 To 235
                ch = "E"
            Case 204 To 207, 236 To 239
                ch = "I"
            Case 209, 241
                ch = "N"
            Case 210 To 214, 242 To 246
                ch = "O"
            Case 217 To 220, 249 To 252
                ch = "U"
        End Select
        If (ch >= "A" And ch <= "Z") Or (ch >= "0" And ch <= "9") Then
            res = res & ch
        ElseIf Len(res) > 0 Then
            If Right$(res, 1) <> " " Then res = res & " "
        End If
    Next i
    AV_Norm = Trim$(res)
End Function


Private Function AV_Matricule(ByVal v As Variant) As String
    Dim s As String
    Dim i As Long
    Dim ch As String
    Dim res As String

    s = AV_Texte(v)
    For i = 1 To Len(s)
        ch = Mid$(s, i, 1)
        If ch >= "0" And ch <= "9" Then res = res & ch
    Next i
    Do While Len(res) > 1 And Left$(res, 1) = "0"
        res = Mid$(res, 2)
    Loop
    AV_Matricule = res
End Function


Private Function AV_Date(ByVal v As Variant) As Date
    Dim s As String
    Dim p() As String
    Dim j As Long
    Dim m As Long
    Dim a As Long

    If IsError(v) Then Exit Function
    If IsEmpty(v) Then Exit Function
    If VarType(v) = vbDate Then
        AV_Date = CDate(v)
        Exit Function
    End If
    If IsNumeric(v) Then
        If CDbl(v) > 20000 And CDbl(v) < 80000 Then
            AV_Date = CDate(Int(CDbl(v)))
            Exit Function
        End If
    End If

    s = AV_Texte(v)
    If s = "" Then Exit Function
    s = Replace(s, "-", "/")
    s = Replace(s, ".", "/")
    s = Replace(s, " ", "/")

    If InStr(s, "/") = 0 Then
        If Len(s) = 8 Then
            j = Val(Left$(s, 2))
            m = Val(Mid$(s, 3, 2))
            a = Val(Right$(s, 4))
            If AV_DateOK(j, m, a) Then AV_Date = DateSerial(a, m, j)
        End If
        Exit Function
    End If

    p = Split(s, "/")
    If UBound(p) < 2 Then Exit Function
    j = Val(p(0))
    m = Val(p(1))
    a = Val(p(2))
    If a < 100 Then a = 2000 + a
    If AV_DateOK(j, m, a) Then AV_Date = DateSerial(a, m, j)
End Function


Private Function AV_DateOK(ByVal j As Long, ByVal m As Long, ByVal a As Long) As Boolean
    If j < 1 Or j > 31 Then Exit Function
    If m < 1 Or m > 12 Then Exit Function
    If a < 2000 Or a > 2100 Then Exit Function
    AV_DateOK = True
End Function


Private Function AV_NomCourt(ByVal chemin As String) As String
    Dim p As Long
    p = InStrRev(chemin, "\")
    If p > 0 Then
        AV_NomCourt = Mid$(chemin, p + 1)
    Else
        AV_NomCourt = chemin
    End If
End Function


'------------------------------------------------------------------------------
'  Registre des operateurs : matricule normalise -> NOM PRENOM exact.
'------------------------------------------------------------------------------
Private Function AV_Registre() As Object
    Dim dic As Object
    Dim ws As Worksheet
    Dim r As Long
    Dim m As String
    Dim nomOp As String

    Set dic = CreateObject("Scripting.Dictionary")
    Set ws = ThisWorkbook.Worksheets("OPERATEURS")
    For r = 7 To 70
        m = AV_Matricule(ws.Cells(r, 1).Value)
        nomOp = AV_Texte(ws.Cells(r, 4).Value)
        If m <> "" And nomOp <> "" Then
            If Not dic.Exists(m) Then dic.Add m, nomOp
        End If
    Next r
    Set AV_Registre = dic
End Function


'------------------------------------------------------------------------------
'  Onglet AVEREES : 17 colonnes. Cree s'il manque, sinon utilise tel quel.
'------------------------------------------------------------------------------
Private Function AV_FeuilleAverees() As Worksheet
    Dim ws As Worksheet
    Dim titres As Variant
    Dim largeurs As Variant
    Dim i As Long

    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets("AVEREES")
    On Error GoTo 0

    If ws Is Nothing Then
        Set ws = ThisWorkbook.Worksheets.Add(After:=ThisWorkbook.Worksheets(ThisWorkbook.Worksheets.Count))
        ws.Name = "AVEREES"
        ws.Tab.Color = RGB(255, 200, 87)
        ws.Cells.Interior.Color = RGB(7, 26, 30)
        ws.Cells.Font.Name = "Arial"
        ws.Cells.Font.Size = 9
        ws.Cells.Font.Color = RGB(234, 246, 244)
        ws.Range("A1").Value = "ERREURS AVEREES - JOURNAL DES LITIGES"
        ws.Range("A1").Font.Size = 14
        ws.Range("A1").Font.Bold = True
        ws.Range("A2").Value = "Une ligne = un litige impute. Extraction LTGREP filtree 5406 / DETA-CART / CLR QTE-CLR REF-vide. Ne rien saisir a la main."
        ws.Range("A2").Font.Size = 8
        ws.Range("A2").Font.Color = RGB(127, 160, 163)

        titres = Array("DATE", "MATRICULE", "NOM PRENOM", "N LITIGE", "RESOLUTION", "MODE PREPA", "MOTIF", "AGENCE", "CLIENT", "REF COMMANDEE", "REF RECUE", "QTE CMD", "QTE LITIGE", "OPE PREPA", "OPE CONTROLE", "SOURCE", "CLE")
        largeurs = Array(11, 11, 24, 13, 12, 12, 20, 24, 26, 16, 16, 9, 10, 11, 13, 30, 20)
        For i = 0 To UBound(titres)
            ws.Cells(4, i + 1).Value = titres(i)
            ws.Cells(4, i + 1).Font.Bold = True
            ws.Cells(4, i + 1).Font.Size = 8
            ws.Cells(4, i + 1).Font.Color = RGB(127, 160, 163)
            ws.Cells(4, i + 1).Interior.Color = RGB(14, 42, 47)
            ws.Cells(4, i + 1).HorizontalAlignment = xlCenter
            ws.Columns(i + 1).ColumnWidth = largeurs(i)
        Next i
        ws.Rows(4).RowHeight = 22
        ws.Columns("A").NumberFormat = "dd/mm/yyyy"
    End If

    ws.Visible = xlSheetVisible
    Set AV_FeuilleAverees = ws
End Function


'------------------------------------------------------------------------------
'  Archive permanente des N de litige.
'------------------------------------------------------------------------------
Private Function AV_FeuilleArchive() As Worksheet
    Dim ws As Worksheet
    Dim titres As Variant
    Dim largeurs As Variant
    Dim i As Long

    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets("ARCHIVE_LITIGES")
    On Error GoTo 0

    If ws Is Nothing Then
        Set ws = ThisWorkbook.Worksheets.Add(After:=ThisWorkbook.Worksheets(ThisWorkbook.Worksheets.Count))
        ws.Name = "ARCHIVE_LITIGES"
        ws.Tab.Color = RGB(229, 72, 77)
        ws.Cells.Interior.Color = RGB(7, 26, 30)
        ws.Cells.Font.Name = "Arial"
        ws.Cells.Font.Size = 9
        ws.Cells.Font.Color = RGB(234, 246, 244)
        ws.Range("A1").Value = "ARCHIVE DES N DE LITIGE"
        ws.Range("A1").Font.Size = 14
        ws.Range("A1").Font.Bold = True
        ws.Range("A2").Value = "NE JAMAIS VIDER CET ONGLET. Chaque numero inscrit ici a deja ete compte comme erreur averee. Le vider ferait recompter les memes litiges au prochain import."
        ws.Range("A2").Font.Size = 8
        ws.Range("A2").Font.Color = RGB(229, 72, 77)

        titres = Array("N LITIGE", "DATE ERREUR", "MATRICULE", "NOM PRENOM", "DATE IMPORT", "SOURCE")
        largeurs = Array(13, 12, 11, 26, 16, 30)
        For i = 0 To UBound(titres)
            ws.Cells(4, i + 1).Value = titres(i)
            ws.Cells(4, i + 1).Font.Bold = True
            ws.Cells(4, i + 1).Font.Size = 8
            ws.Cells(4, i + 1).Font.Color = RGB(127, 160, 163)
            ws.Cells(4, i + 1).Interior.Color = RGB(14, 42, 47)
            ws.Cells(4, i + 1).HorizontalAlignment = xlCenter
            ws.Columns(i + 1).ColumnWidth = largeurs(i)
        Next i
        ws.Rows(4).RowHeight = 22
    End If

    ws.Visible = xlSheetVisible
    Set AV_FeuilleArchive = ws
End Function


Private Function AV_Archive(wsArc As Worksheet, wsAv As Worksheet) As Object
    Dim dic As Object
    Dim der As Long
    Dim r As Long
    Dim lit As String
    Dim donnees As Variant
    Dim tt() As Variant
    Dim n As Long

    Set dic = CreateObject("Scripting.Dictionary")

    der = AV_DerLigne(wsArc, "1", 5)
    If der >= 5 Then
        donnees = AV_Bloc(wsArc, 5, der, 1, 1)
        For r = 1 To UBound(donnees, 1)
            lit = AV_Texte(donnees(r, 1))
            If lit <> "" Then
                If Not dic.Exists(lit) Then dic.Add lit, 1
            End If
        Next r
    End If

    If dic.Count = 0 Then
        der = AV_DerLigne(wsAv, "1,3,4", 5)
        If der >= 5 Then
            donnees = AV_Bloc(wsAv, 5, der, 1, 4)
            ReDim tt(1 To UBound(donnees, 1), 1 To 6)
            n = 0
            For r = 1 To UBound(donnees, 1)
                lit = AV_Texte(donnees(r, 4))
                If lit <> "" Then
                    If Not dic.Exists(lit) Then
                        dic.Add lit, 1
                        n = n + 1
                        tt(n, 1) = lit
                        tt(n, 2) = donnees(r, 1)
                        tt(n, 3) = donnees(r, 2)
                        tt(n, 4) = donnees(r, 3)
                        tt(n, 5) = Date
                        tt(n, 6) = "amorcage depuis AVEREES"
                    End If
                End If
            Next r
            If n > 0 Then
                wsArc.Range("A5").Resize(n, 6).Value = tt
                wsArc.Range("B5:B" & 4 + n).NumberFormat = "dd/mm/yyyy"
                wsArc.Range("E5:E" & 4 + n).NumberFormat = "dd/mm/yyyy"
            End If
        End If
    End If

    Set AV_Archive = dic
End Function


'------------------------------------------------------------------------------
Private Sub AV_EcrireAverees(wsAv As Worksheet, lot As Collection)
    Dim der As Long
    Dim n As Long
    Dim i As Long
    Dim it As Variant
    Dim tt() As Variant
    Dim r As Long

    n = lot.Count
    If n = 0 Then Exit Sub

    AV_Liberer wsAv, 4
    der = AV_DerLigne(wsAv, "1,3,4", 5)
    If der < 4 Then der = 4

    ReDim tt(1 To n, 1 To 16)
    i = 0
    For Each it In lot
        i = i + 1
        tt(i, 1) = CDate(it(0))
        tt(i, 2) = ""
        tt(i, 3) = it(1)
        tt(i, 4) = it(2)
        tt(i, 5) = it(3)
        tt(i, 6) = it(4)
        tt(i, 7) = it(5)
        tt(i, 8) = it(6)
        tt(i, 9) = it(7)
        tt(i, 10) = it(8)
        tt(i, 11) = it(9)
        tt(i, 12) = it(10)
        tt(i, 13) = it(11)
        tt(i, 14) = it(12)
        tt(i, 15) = it(13)
        tt(i, 16) = it(14)
    Next it

    wsAv.Range("A" & der + 1).Resize(n, 16).Value = tt

    der = AV_DerLigne(wsAv, "1,3,4", 5)
    wsAv.Range("A5:A" & der).NumberFormat = "dd/mm/yyyy"
    wsAv.Range("B5:B" & der).Formula = "=IF($C5="""","""",IFERROR(INDEX(OPERATEURS!$A$7:$A$70,MATCH($C5,OPERATEURS!$D$7:$D$70,0)),""""))"
    wsAv.Range("Q5:Q" & der).Formula = "=IF($C5="""","""",$A5&""|""&$C5)"

    For r = 5 To der
        If AV_Texte(wsAv.Cells(r, 15).Value) <> "" Then
            wsAv.Range(wsAv.Cells(r, 14), wsAv.Cells(r, 15)).Font.Color = RGB(255, 200, 87)
        End If
    Next r

    On Error Resume Next
    wsAv.Sort.SortFields.Clear
    wsAv.Sort.SortFields.Add Key:=wsAv.Range("A5:A" & der), Order:=xlAscending
    wsAv.Sort.SortFields.Add Key:=wsAv.Range("C5:C" & der), Order:=xlAscending
    wsAv.Sort.SetRange wsAv.Range("A5:Q" & der)
    wsAv.Sort.Header = xlNo
    wsAv.Sort.Apply
    On Error GoTo 0
    AV_ReposerFiltre wsAv, 4, "1,3,4"
End Sub


Private Sub AV_EcrireArchive(wsArc As Worksheet, lot As Collection)
    Dim der As Long
    Dim n As Long
    Dim i As Long
    Dim it As Variant
    Dim tt() As Variant

    n = lot.Count
    If n = 0 Then Exit Sub

    AV_Liberer wsArc, 4
    der = AV_DerLigne(wsArc, "1,2,4", 5)
    If der < 4 Then der = 4

    ReDim tt(1 To n, 1 To 6)
    i = 0
    For Each it In lot
        i = i + 1
        tt(i, 1) = it(2)
        tt(i, 2) = CDate(it(0))
        tt(i, 3) = ""
        tt(i, 4) = it(1)
        tt(i, 5) = Date
        tt(i, 6) = it(14)
    Next it

    wsArc.Range("A" & der + 1).Resize(n, 6).Value = tt

    der = AV_DerLigne(wsArc, "1,2,4", 5)
    wsArc.Range("B5:B" & der).NumberFormat = "dd/mm/yyyy"
    wsArc.Range("E5:E" & der).NumberFormat = "dd/mm/yyyy"
    wsArc.Range("C5:C" & der).Formula = "=IF($D5="""","""",IFERROR(INDEX(OPERATEURS!$A$7:$A$70,MATCH($D5,OPERATEURS!$D$7:$D$70,0)),""""))"
End Sub


'------------------------------------------------------------------------------
'  PROD colonne M : nombre de litiges avereees de la journee pour la personne.
'------------------------------------------------------------------------------
Private Sub AV_BrancherColonneM()
    Dim wsP As Worksheet
    Dim der As Long

    On Error Resume Next
    Set wsP = ThisWorkbook.Worksheets("PROD")
    On Error GoTo 0
    If wsP Is Nothing Then Exit Sub

    der = AV_DerLigne(wsP, "1,3", 5)
    If der < 5 Then Exit Sub

    wsP.Range("M5:M" & der).Formula = "=IF($C5="""","""",COUNTIFS(AVEREES!$A$5:$A$20000,$A5,AVEREES!$C$5:$C$20000,$C5))"
End Sub


'------------------------------------------------------------------------------
'  Rebranche le bouton 3 de l'onglet IMPORT sur cette macro (fond sans texte).
'------------------------------------------------------------------------------
Private Sub AV_BrancherBouton()
    Dim ws As Worksheet
    Dim sh As Shape

    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets("IMPORT")
    If ws Is Nothing Then Exit Sub
    For Each sh In ws.Shapes
        If sh.Name = "PP_BTN_3" Then
            sh.OnAction = "AV_ImporterAverees"
            ' 01/12/2026 : le libelle est porte par PP_BTN_3_texte. L'ancien texte
            ' de la forme de fond se lisait derriere le bouton : on l'efface.
            sh.TextFrame2.TextRange.Text = ""
        End If
    Next sh
    On Error GoTo 0
End Sub


Private Sub AV_Rapport(ByVal corps As String)
    Dim ws As Worksheet

    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets("IMPORT")
    If Not ws Is Nothing Then
        ws.Range("J20").Value = Format$(Now, "dd/mm/yyyy hh:mm") & vbLf & vbLf & "IMPORT ERREURS AVEREES" & vbLf & String(22, "-") & vbLf & corps
    End If
    On Error GoTo 0
End Sub


'------------------------------------------------------------------------------
'  Fiabilite (17/09/2026) : outils propres au module, qui reste autonome.
'------------------------------------------------------------------------------
Private Function AV_Bloc(ws As Worksheet, ByVal l1 As Long, ByVal l2 As Long, ByVal c1 As Long, ByVal c2 As Long) As Variant
    Dim v As Variant
    Dim t As Variant

    v = ws.Range(ws.Cells(l1, c1), ws.Cells(l2, c2)).Value
    If IsArray(v) Then
        AV_Bloc = v
    Else
        ReDim t(1 To 1, 1 To 1)
        t(1, 1) = v
        AV_Bloc = t
    End If
End Function


Private Function AV_Vide(ByVal v As Variant) As Boolean
    If IsError(v) Then Exit Function
    If IsEmpty(v) Or IsNull(v) Then
        AV_Vide = True
    ElseIf VarType(v) = vbString Then
        AV_Vide = (Len(Trim$(Replace(v, ChrW(160), " "))) = 0)
    End If
End Function


' Derniere ligne non vide parmi plusieurs colonnes, lecture complete :
' filtres et lignes masquees sans effet. ligneMin - 1 si tout est vide.
Private Function AV_DerLigne(ws As Worksheet, ByVal colonnes As String, ByVal ligneMin As Long) As Long
    Dim fin As Long
    Dim cols() As String
    Dim i As Long
    Dim c As Long
    Dim t As Variant
    Dim r As Long
    Dim meilleur As Long

    If ligneMin < 1 Then ligneMin = 1
    meilleur = ligneMin - 1
    fin = ws.UsedRange.Row + ws.UsedRange.Rows.Count - 1
    If fin >= ligneMin Then
        cols = Split(colonnes, ",")
        For i = LBound(cols) To UBound(cols)
            c = CLng(Val(cols(i)))
            If c >= 1 Then
                t = AV_Bloc(ws, ligneMin, fin, c, c)
                For r = UBound(t, 1) To 1 Step -1
                    If ligneMin + r - 1 <= meilleur Then Exit For
                    If Not AV_Vide(t(r, 1)) Then
                        meilleur = ligneMin + r - 1
                        Exit For
                    End If
                Next r
            End If
        Next i
    End If
    AV_DerLigne = meilleur
End Function


' Criteres de filtre retires, lignes de donnees demasquees.
Private Sub AV_Liberer(ws As Worksheet, ByVal ligneEntete As Long)
    Dim fin As Long

    On Error Resume Next
    If ws.FilterMode Then ws.ShowAllData
    fin = ws.UsedRange.Row + ws.UsedRange.Rows.Count - 1
    If fin > ligneEntete Then ws.Rows((ligneEntete + 1) & ":" & fin).Hidden = False
    On Error GoTo 0
End Sub


' Fleches de filtre etendues a toutes les lignes, sans critere.
Private Sub AV_ReposerFiltre(ws As Worksheet, ByVal ligneEntete As Long, ByVal colonnes As String)
    Dim c1 As Long
    Dim c2 As Long
    Dim der As Long
    Dim couvert As Long

    On Error GoTo sortie
    If Not ws.AutoFilterMode Then Exit Sub
    If ws.AutoFilter.Range.Row <> ligneEntete Then Exit Sub
    c1 = ws.AutoFilter.Range.Column
    c2 = c1 + ws.AutoFilter.Range.Columns.Count - 1
    couvert = ws.AutoFilter.Range.Row + ws.AutoFilter.Range.Rows.Count - 1
    der = AV_DerLigne(ws, colonnes, ligneEntete + 1)
    If der <= ligneEntete Or der <= couvert Then Exit Sub
    ws.AutoFilterMode = False
    ws.Range(ws.Cells(ligneEntete, c1), ws.Cells(der, c2)).AutoFilter
sortie:
End Sub
